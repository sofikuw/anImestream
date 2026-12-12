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
2. Get a paid Apple Developer account if there is not one yet, and run a
   TestFlight public link for the people who want one-tap. That is the ceiling
   for legitimate convenience on iOS.
3. Document AltStore/SideStore as the no-account path, including the 7-day
   refresh for free Apple IDs.
4. Never ship, link, or recommend a DNS profile or a third-party certificate.
   If a user asks why, point at the revocation paragraph above.

If App Store review ever becomes the goal, the provider system is actually the
easier part to defend: extensions are disabled by default, user-added catalogs
are explicit, and nothing is bundled. The content sources are the hard part, and
no signing trick changes that review outcome.
