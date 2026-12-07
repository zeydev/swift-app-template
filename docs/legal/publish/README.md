# Publish the legal pages

## Render

```
pip install markdown-it-py
py -3 render.py out
```

This writes `out/privacy.html` and `out/terms.html` from the Markdown in `docs/legal/`, using `template.html`. It stops if any `{{PLACEHOLDER}}` is left, and it strips `<!-- OPTIONAL -->` markers. Raw HTML in the Markdown is not passed through.

Edit `template.html` to match your brand. It loads no external fonts or scripts, so it adds no vendor to your policy. If you add web analytics or hosted fonts, disclose them in the policy.

## Host

The pages must be at stable public URLs, because App Store Connect and the Terms link to them (`https://{{WEBSITE}}/privacy.html` and `/terms.html`).

- **GitHub Pages:** copy `out/*.html` into a repo's `docs/` folder or `gh-pages` branch, enable Pages, and add your custom domain. GitHub receives visitor IP addresses; mention the host in the policy's website section if you have one.
- **Existing website (Vercel, Netlify, Cloudflare Pages):** copy the two files into the site's static folder. Check what analytics or beacons the host injects into served pages and disclose them.
- **Supabase Storage:** create a public bucket, upload both files with content type `text/html`. The URLs are long and on the Supabase domain, so prefer a custom domain host for App Store links.

After publishing, open both URLs on a phone and check the effective date and contact email.
