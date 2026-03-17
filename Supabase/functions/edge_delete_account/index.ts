import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

type DeletionHousehold = {
  id: string;
  name: string;
  other_member_count: number;
};

type DeletionImpact = {
  message: string;
  households_to_delete: DeletionHousehold[];
  households_to_leave: DeletionHousehold[];
  affected_member_count: number;
  total_pets_deleted: number;
  total_events_deleted: number;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

    if (!supabaseUrl || !anonKey || !serviceRoleKey) {
      return jsonResponse(
        { message: "Edge function is missing required Supabase environment variables." },
        500
      );
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return jsonResponse({ message: "Missing auth header" }, 401);
    }

    const accessToken = extractBearerToken(authHeader);
    if (!accessToken) {
      return jsonResponse({ message: "Authorization header must be a Bearer token." }, 401);
    }

    const userClient = createClient(supabaseUrl, anonKey, {
      global: {
        headers: {
          Authorization: authHeader,
        },
      },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError) {
      return jsonResponse({ message: userError.message }, 401);
    }
    const user = userData.user;
    if (!user) {
      return jsonResponse({ message: "Unauthenticated" }, 401);
    }
    const adminClient = createClient(supabaseUrl, serviceRoleKey);

    const body = await parseBody(req);
    const dryRun = body.dry_run !== false;

    const impact = await calculateImpact(adminClient, user.id);

    if (!dryRun) {
      await executeDeletion(adminClient, user.id, impact);
    }

    const message = dryRun
      ? "Deletion preview generated."
      : "Account deleted successfully.";

    return jsonResponse({ ...impact, message });
  } catch (error) {
    return jsonResponse({ message: `${error}` }, 500);
  }
});

async function parseBody(req: Request): Promise<{ dry_run?: boolean }> {
  try {
    return await req.json();
  } catch {
    return {};
  }
}

async function calculateImpact(client: ReturnType<typeof createClient>, userID: string): Promise<DeletionImpact> {
  const { data: memberships, error: membershipsError } = await client
    .from("household_members")
    .select("household_id, role, status")
    .eq("user_id", userID)
    .eq("status", "active");

  if (membershipsError) {
    throw new Error(membershipsError.message);
  }

  const householdIDs = (memberships ?? []).map((row) => row.household_id);
  if (householdIDs.length === 0) {
    return {
      message: "No active household memberships found.",
      households_to_delete: [],
      households_to_leave: [],
      affected_member_count: 0,
      total_pets_deleted: 0,
      total_events_deleted: 0,
    };
  }

  const { data: households, error: householdsError } = await client
    .from("households")
    .select("id, name, billing_owner_user_id")
    .in("id", householdIDs);

  if (householdsError) {
    throw new Error(householdsError.message);
  }

  const { data: ownerRows, error: ownersError } = await client
    .from("household_members")
    .select("household_id, user_id")
    .in("household_id", householdIDs)
    .eq("role", "owner")
    .eq("status", "active");

  if (ownersError) {
    throw new Error(ownersError.message);
  }

  const ownerIDsByHousehold = new Map<string, Set<string>>();
  for (const row of ownerRows ?? []) {
    const current = ownerIDsByHousehold.get(row.household_id) ?? new Set<string>();
    current.add(row.user_id);
    ownerIDsByHousehold.set(row.household_id, current);
  }

  const { data: memberRows, error: membersError } = await client
    .from("household_members")
    .select("household_id, user_id")
    .in("household_id", householdIDs)
    .eq("status", "active");

  if (membersError) {
    throw new Error(membersError.message);
  }

  const memberCountsByHousehold = new Map<string, number>();
  for (const row of memberRows ?? []) {
    if (row.user_id === userID) continue;
    memberCountsByHousehold.set(
      row.household_id,
      (memberCountsByHousehold.get(row.household_id) ?? 0) + 1
    );
  }

  const householdByID = new Map((households ?? []).map((row) => [row.id, row.name]));
  const billingOwnerByHousehold = new Map((households ?? []).map((row) => [row.id, row.billing_owner_user_id]));

  const householdsToDelete: DeletionHousehold[] = [];
  const householdsToLeave: DeletionHousehold[] = [];
  const blockedHouseholds: DeletionHousehold[] = [];

  for (const membership of memberships ?? []) {
    const householdID = membership.household_id;
    const otherMembers = memberCountsByHousehold.get(householdID) ?? 0;
    const owners = ownerIDsByHousehold.get(householdID) ?? new Set<string>();
    const isBillingOwner = billingOwnerByHousehold.get(householdID) === userID;
    const isSoleOwner = isBillingOwner && otherMembers == 0 && owners.size <= 1;

    const record: DeletionHousehold = {
      id: householdID,
      name: householdByID.get(householdID) ?? "Unnamed household",
      other_member_count: otherMembers,
    };

    if (isSoleOwner) {
      householdsToDelete.push(record);
    } else if (isBillingOwner && otherMembers > 0) {
      blockedHouseholds.push(record);
    } else {
      householdsToLeave.push(record);
    }
  }

  const deletionHouseholdIDs = householdsToDelete.map((row) => row.id);

  let totalPetsDeleted = 0;
  let totalEventsDeleted = 0;

  if (deletionHouseholdIDs.length > 0) {
    const { count: petCount, error: petCountError } = await client
      .from("pets")
      .select("id", { count: "exact", head: true })
      .in("household_id", deletionHouseholdIDs);

    if (petCountError) {
      throw new Error(petCountError.message);
    }
    totalPetsDeleted = petCount ?? 0;

    const { count: eventCount, error: eventCountError } = await client
      .from("potty_events")
      .select("id", { count: "exact", head: true })
      .in("household_id", deletionHouseholdIDs);

    if (eventCountError) {
      throw new Error(eventCountError.message);
    }
    totalEventsDeleted = eventCount ?? 0;
  }

  const affectedMemberCount = householdsToDelete.reduce(
    (sum, row) => sum + row.other_member_count,
    0
  );

  const message = blockedHouseholds.length > 0
    ? "Transfer billing ownership before deleting your account from shared households."
    : "Deletion preview generated.";

  return {
    message,
    households_to_delete: householdsToDelete,
    households_to_leave: householdsToLeave,
    affected_member_count: affectedMemberCount,
    total_pets_deleted: totalPetsDeleted,
    total_events_deleted: totalEventsDeleted,
  };
}

async function executeDeletion(
  client: ReturnType<typeof createClient>,
  userID: string,
  impact: DeletionImpact
): Promise<void> {
  const { data: blockedHouseholds, error: blockedHouseholdsError } = await client
    .from("households")
    .select("id")
    .eq("billing_owner_user_id", userID);

  if (blockedHouseholdsError) {
    throw new Error(blockedHouseholdsError.message);
  }

  const blockedHouseholdIDs = (blockedHouseholds ?? []).map((row) => row.id);
  if (blockedHouseholdIDs.length > 0) {
    const { data: blockedMembers, error: blockedMembersError } = await client
      .from("household_members")
      .select("household_id, user_id")
      .in("household_id", blockedHouseholdIDs)
      .eq("status", "active");

    if (blockedMembersError) {
      throw new Error(blockedMembersError.message);
    }

    const otherMemberCounts = new Map<string, number>();
    for (const row of blockedMembers ?? []) {
      if (row.user_id === userID) continue;
      otherMemberCounts.set(row.household_id, (otherMemberCounts.get(row.household_id) ?? 0) + 1);
    }

    if ([...otherMemberCounts.values()].some((count) => count > 0)) {
      throw new Error("Transfer billing ownership before deleting your account from shared households.");
    }
  }

  const leaveHouseholdIDs = impact.households_to_leave.map((row) => row.id);
  const deleteHouseholdIDs = impact.households_to_delete.map((row) => row.id);

  if (leaveHouseholdIDs.length > 0) {
    const { error: removeMembershipError } = await client
      .from("household_members")
      .delete()
      .eq("user_id", userID)
      .in("household_id", leaveHouseholdIDs);

    if (removeMembershipError) {
      throw new Error(removeMembershipError.message);
    }
  }

  if (deleteHouseholdIDs.length > 0) {
    const { error: deleteHouseholdsError } = await client
      .from("households")
      .delete()
      .in("id", deleteHouseholdIDs)
      .eq("billing_owner_user_id", userID);

    if (deleteHouseholdsError) {
      throw new Error(deleteHouseholdsError.message);
    }
  }

  const { error: deleteUserError } = await client.auth.admin.deleteUser(userID);
  if (deleteUserError) {
    throw new Error(deleteUserError.message);
  }
}

function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function extractBearerToken(authHeader: string): string | null {
  const lower = authHeader.toLowerCase();
  if (!lower.startsWith("bearer ")) {
    return null;
  }
  const token = authHeader.slice(7).trim();
  return token.length > 0 ? token : null;
}
