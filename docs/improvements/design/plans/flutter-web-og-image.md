# Fix: Shared links show only a bare URL

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/flutter-web-og-image
- **Needs new dependency**: none

## Why

When someone shares AroundU's web link in WhatsApp, Slack, or X, it appears as plain text with no title, description, or picture. Open Graph and X tags give it a proper preview card.

## Where

`web/index.html` has a description and title, but no `og:` or `twitter:` tags:

```html
<!-- web/index.html:32 — current -->
  <meta name="description" content="AroundU - Discover and connect with people around you.">
  <meta name="google-signin-client_id" content="243543134711-fmdoujf792lj63nld2af2k210v3ltmuo.apps.googleusercontent.com">
```

```html
<!-- web/index.html:47 — current -->
  <title>AroundU</title>
```

The live web origin is not committed in the repo (`DEPLOYMENT_GUIDE.md` uses `https://your-web-domain.example`). Use `https://aroundu.app` as the canonical origin; if the team's real origin is different, replace it in every URL below.

## The fix

Add absolute Open Graph and X tags in `<head>`. `og:image` must be an absolute URL, 1200×630, and X needs its own `twitter:image`.

```html
<!-- target, add in <head> right before <title>AroundU</title> -->
  <!-- Open Graph -->
  <meta property="og:title" content="AroundU – Discover and connect with people around you">
  <meta property="og:description" content="AroundU helps you discover and connect with people around you.">
  <meta property="og:image" content="https://aroundu.app/og-image.png">
  <meta property="og:url" content="https://aroundu.app">
  <meta property="og:type" content="website">

  <!-- X / Twitter -->
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="AroundU – Discover and connect with people around you">
  <meta name="twitter:description" content="AroundU helps you discover and connect with people around you.">
  <meta name="twitter:image" content="https://aroundu.app/og-image.png">
```

## Steps

1. Edit `web/index.html` and add the ten meta tags above in `<head>` before `<title>AroundU</title>`.
2. If `https://aroundu.app` is not the real origin, replace it in `og:image`, `og:url`, and `twitter:image` with the real origin. Keep the URLs absolute.
3. Make sure a 1200×630 PNG exists at `web/og-image.png` (a branded card with the app name and logo). If no such file can be produced, leave the tags in place — title and description still render, and the image can be added later without code changes.

## Check it

`grep -c "og:title\|og:image" web/index.html` → 1 (the line count check below is what matters).
`grep -c "twitter:card" web/index.html` → 1.
`grep -c "og:image" web/index.html` → 1.
`grep -c "twitter:image" web/index.html` → 1.
`grep -c "https://aroundu.app/og-image.png" web/index.html` → 2.

## Don't touch

- The CSP meta tag, script tags, loader, or `<body>` splash.
- No Dart code changes, no new dependencies.

## STOP if

- `web/index.html` doesn't contain the quoted `<title>` line.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
