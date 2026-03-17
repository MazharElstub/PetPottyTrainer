# Pet Manager Website

This is a static Netlify-ready marketing and compliance site for Pet Manager.

## Routes
- `/`
- `/support/`
- `/privacy/`
- `/terms/`
- `/privacy-choices/`
- `/accessibility/`
- `/eu-labels/`

## Netlify
- Publish directory: `website`
- Config file: `/Users/mazharelstub/Documents/New project/PetManager_iOS/netlify.toml`

## Launch-time replacements
- Replace `support@petmanager.app`, `privacy@petmanager.app`, and `accessibility@petmanager.app`
- Replace placeholder legal business name and postal address
- Replace the homepage App Store CTA target in `/Users/mazharelstub/Documents/New project/PetManager_iOS/website/index.html`
- If your final Netlify or custom domain differs from `https://pet-manager-app.netlify.app`, update:
  - `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetPottyTrainer/Info.plist`

## App Store Connect mapping
- Support URL -> `/support/`
- Privacy Policy URL -> `/privacy/`
- Marketing URL -> `/`
- Optional User Privacy Choices URL -> `/privacy-choices/`
- Optional Accessibility URL -> `/accessibility/`
- Optional Labels and Markings URL -> `/eu-labels/`
