import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return new Response(JSON.stringify({ message: "Missing auth header" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const client = createClient(url, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const user = (await client.auth.getUser()).data.user;
    if (!user) {
      return new Response(JSON.stringify({ message: "Unauthenticated" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const body = await req.json();
    const { household_id, email, role } = body;

    if (!household_id || !email) {
      return new Response(JSON.stringify({ message: "household_id and email are required" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const token = crypto.randomUUID();
    const normalizedEmail = String(email).trim().toLowerCase();
    const normalizedRole = role ?? "logger";

    const { data: invitation, error } = await client
      .from("invitations")
      .insert({
        household_id,
        email: normalizedEmail,
        role: normalizedRole,
        token_hash: token,
        expires_at: new Date(Date.now() + 1000 * 60 * 60 * 24 * 7).toISOString(),
        created_by: user.id,
      })
      .select("*")
      .single();

    if (error) {
      return new Response(JSON.stringify({ message: error.message }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const share_url = `petpottytrainer://invite?token=${encodeURIComponent(token)}`;

    return new Response(JSON.stringify({
      message: `Invite created for ${normalizedEmail}`,
      invitation,
      share_url,
    }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (error) {
    return new Response(JSON.stringify({ message: `${error}` }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
