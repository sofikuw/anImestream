# iOS distribution

The iOS job already ships the right artifact: an **unsigned IPA**
(`Divergent-<version>-ios-unsigned.ipa`), built with `xcodebuild` and zipped from
`Payload/Runner.app`. Everything below is about what to do with it.

## Options that hold up

| Channel | Reach | Cost | Notes |
| --- | --- | --- | --- |
| App Store | Everyone | $99/yr | Review. A streaming client that opens user-supplied sources is a policy risk (Guideline 4.7 / 5.2), so treat this as uncertain rather than impossible |
| TestFlight | 10,000 external testers, public link | $99/yr | The only legitimate one-tap install on a stock device. Beta review is much lighter than App Store review; builds expire after 90 days |
| Ad Hoc | 100 devices/yr, UDIDs collected | $99/yr | Good for a small beta ring, not for public distribution |
| User-signed sideload | Anyone willing to sign | Free (7-day cert) or $99/yr | AltStore, SideStore, Feather, ESign. The user supplies the certificate; we ship the unsigned IPA |
| EU alternative distribution | EU, iOS 17.4+ | $99/yr + notarization | Marketplace or web distribution; web distribution needs a very large install base and an EU entity. Not realistic for a fork |
| Jailbroken / TrollStore | Niche | — | Not a distribution strategy |

The last two rows are why the unsigned IPA is the asset, not a limitation: it is
the only form that works with every signing route at once, and it keeps the
"bring your own identity" model consistent with how the Android side is built.

A web page can legitimately:

- host the unsigned IPA, its SHA-256, and the release notes;
- link a TestFlight public URL when there is one;
- link AltStore/SideStore setup instructions, which sign with the user's own
  Apple ID;
- serve an `itms-services://` manifest for an IPA **the user has already signed
  themselves** — that is how AltStore-style installers work.

## Free, and easy: pick two

"Free", "installable by someone non-technical", and "one tap from a web page" do
not coexist on iOS. Without a paid Apple Developer Program membership there is no
certificate you can sign with, and no service can sign for you without either
their key or your Apple ID.

The app is not the obstacle. `ios/Runner` has no entitlements file, no app
groups, no push, no extensions and a 15.0 deployment target, so a free personal
team signs it unchanged. The limits are Apple's: a 7-day certificate, 3 apps at
a time, and no way to install without a signing step.

### SideStore — best free path

One-time computer step to generate a pairing file, then install and refresh
on-device over a local VPN profile. No paid account, no AltServer on every
refresh.

- **User experience:** 10–15 minutes with a guide and a computer, then mostly
  automatic for as long as the refresh keeps happening.
- **Limits:** 7-day certificate, 3 apps, the VPN profile has to stay installed.
  If refresh is missed the app stops launching until it is re-signed.
- **Docs:** <https://sidestore.io>

### TrollStore — only when the device qualifies

Permanent, no expiry, no computer, no refresh — but it depends on a CoreTrust
bug that only exists on **iOS 14.0–16.6.1 and 17.0**. Everything newer is out.
Tell users to check Settings → General → About → Software Version first; for the
ones inside the range it is by far the easiest install, for everyone else it is
irrelevant.

### AltStore Classic — worse than SideStore here

Needs AltServer running on a computer on the same network every 7 days. Fine for
someone with a PC that stays on, painful for everyone else.

### The $99 answer

TestFlight is the only one-tap path that does not depend on the user's
willingness to follow a guide: 10,000 external testers, a public link, builds
that expire after 90 days, a light beta review. One paid membership covers
TestFlight, Ad Hoc and the App Store at once, so it is the single thing that
converts "guide" into "link".

Apple's fee waivers cover nonprofits, accredited schools and government bodies,
not individuals or GPL projects, so a donation goal is the realistic route. If
the project has any user base at all, $99/yr is a small, one-time-per-year ask —
and it is cheaper than the support burden of a certificate service that gets
revoked.

## The certificate-and-DNS route

Sites like `applejr.net` are not a signing authority. They redistribute Apple
Developer **Enterprise Program** certificates issued to named organisations —
the site lists them by name — together with configuration profiles that override
DNS so Apple's install and revocation checks resolve to their servers, and a
signer that re-signs an uploaded IPA with one of those certificates.

It looks like a one-tap install. It is not a distribution channel you control,
and it fails in ways that are expensive:

- **The key is not yours.** Whoever holds the certificate signs the build. They
  can produce a different build under the same bundle ID, and users have no way
  to tell. Your update channel becomes their signing service.
- **Revocation is immediate and total.** Apple revokes abused enterprise
  certificates regularly. When that happens every install signed with it stops
  launching — not "needs reinstalling", stops launching — for all users at once,
  with no warning and no fix you can ship.
- **The DNS profile is device-wide.** It changes resolution for the whole phone,
  not just the install, and it exists to make verification checks pass that
  would otherwise fail. Asking users to install it is asking them to weaken
  every app on the device so one can install.
- **It violates the program it borrows from.** Enterprise certificates are for
  distributing to an organisation's own employees. Using one for public
  distribution is outside Apple's terms, and accounts associated with
  certificate abuse get terminated — including a legitimate developer account
  used for TestFlight.
- **There is no operational story.** No symbolication, no crash reports, no
  staged rollout, no way to pull a bad build. The first you hear about a broken
  release is a user report, if you hear at all.

The honest summary: that route distributes the app under someone else's
identity, through a mechanism Apple actively hunts, to users who had to disable
a security check first. It is not "installing our app from our webpage"; it is
"installing a build someone else signed, from a page that taught the user to
trust a DNS override".

## Recommendation

1. Keep shipping the unsigned IPA with a SHA-256 next to it.
2. Write one `ios-install` page with two paths: **SideStore** (free, one-time
   computer, explain the 7-day refresh honestly) and **TestFlight** (link it the
   day the membership exists). Tell users to check their iOS version for
   TrollStore first — for 14.0–16.6.1 and 17.0 it is a one-tap permanent install.
3. Treat the $99 membership as a funding goal, not a permanent no. It is the
   only thing that turns the guide into a link, and it is one line on a Ko-fi or
   GitHub Sponsors page.
4. Never ship, link, or recommend a DNS profile or a third-party certificate.
   If a user asks why, point at the revocation paragraph above.

If App Store review ever becomes the goal, the provider system is actually the
easier part to defend: extensions are disabled by default, user-added catalogs
are explicit, and nothing is bundled. The content sources are the hard part, and
no signing trick changes that review outcome.
