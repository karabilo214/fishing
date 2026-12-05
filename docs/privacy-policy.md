## Page URL
- https://fishtactix.com/privacy

# Privacy Policy — FishTactix

## 1. Introduction

FishTactix: Fishing Assistant ("FishTactix", "the App", "we", "our") is a mobile application designed to provide fishing forecasts, environmental information, waterbody analysis, fishing recommendations and personal fishing records.

This Privacy Policy explains how we collect, process, store, protect and disclose information when you use FishTactix and its related services.

**Application package:** com.fishtactix.app\
**Website:** https://fishtactix.com\
**Data controller:** Karabylo Volodymyr\
**Privacy contact:** support@fishtactix.com

## 2. Information We Collect

Depending on the features you use, we may process the following categories of information.

### 2.1. Account information

When you create an account, we may collect:

- Email address;
- Username or display name;
- Account identifier;
- Authentication information;
- Language and application preferences;
- Fishing experience and preferences.

If you sign in using Google, we receive the account information necessary to authenticate you. We do not receive your Google account password.

Passwords created directly within FishTactix are stored using secure password hashing.

### 2.2. Location information

With your permission, FishTactix may access your device location to:

- Identify nearby waterbodies;
- Provide local weather and fishing forecasts;
- Display your position on a map;
- Calculate distances and estimated travel times;
- Provide location-specific fishing recommendations.

When you enter a place name or confirm a point for trip planning, the App also processes your search text and the selected point's coordinates. These actions do not require device location permission.

Location information may be processed by our servers and relevant service providers when necessary to deliver these features.

Your personal fishing locations are private by default.

You can manage or revoke location permissions through your device settings.

### 2.3. Fishing activity and preferences

When you use fishing-related features, we may process:

- Selected and favourite waterbodies;
- Target fish species;
- Fishing methods and preferences;
- Fishing dates and duration;
- Catch records and unsuccessful fishing sessions;
- Environmental conditions associated with fishing activity;
- Saved forecasts and feedback on recommendations.

This information is used to provide fishing-related functionality and personalise your experience.

### 2.4. Technical and diagnostic information

We may process technical information necessary to operate, maintain and secure the App, including:

- IP address;
- Device type and operating system;
- Application version;
- Session and device identifiers;
- Application errors and crash reports;
- Security and authentication events.

Diagnostic information is subject to data minimisation measures.

### 2.5. Photographs

When you select a photograph for a supported photo feature, the App processes its image content locally to prepare a resized photo and thumbnail, correct orientation, remove unnecessary embedded metadata and calculate file checksums. Before upload, you choose normal or compact processed-image quality and preview the result. This choice does not silently change with network speed. An app-managed original copy is kept locally by default; you can change whether to keep that copy. Choosing compact quality does not replace that retained original. Original files are not uploaded to FishTactix servers.

Guest photos remain on the device. For a signed-in account, requesting cloud upload sends the processed photo and thumbnail, their checksums, a photo identifier and photo category to FishTactix. These server copies are private and accessible through owner-checked authenticated requests. The current storage budgets for processed photos and thumbnails are 100 MiB per account and 5 GiB across the service; these are storage limits, not AI allowances.

At explicit sign-out, the App offers a choice to keep or remove app-managed local photos. Session expiry keeps them. Kept photos remain associated with their owner and are not made available to another account. Removing local photos at sign-out does not delete copies already stored in the online account. Photo content can itself contain personal details; removing embedded metadata does not make an image anonymous.

This photo-storage flow does not publish photos to a public gallery or send them to an AI provider. Photo files, their original filenames and embedded metadata are excluded from diagnostic submissions.

### 2.6. Private tackle inventory

When you use the tackle library, the App stores the categories, names, optional descriptions and measurements, quantities, availability, archive state, notes and selected photo references that you enter. Guest entries remain local. For signed-in accounts, saving an entry queues its fields and selected processed photo copies for private synchronisation; the App explains this before saving. App-managed original photos remain on the device according to your photo setting.

Deleting an entry asks whether its photos should also be deleted. Photos used by another tackle entry are preserved. Deletions waiting for a connection remain pending; confirmed logical deletion and physical file cleanup are separate, as described in section 2.5.

If external AI recommendations are later enabled, a restricted inventory projection may include category, quantity, length and weight of currently available, non-archived entries with quantity greater than zero, together with request-local references. This projection excludes item names, free-text fields, notes, photographs, account identifiers and persistent inventory identifiers. The current release does not activate external AI calls.

### 2.7. Optional tackle photo recognition

Photo recognition is a separate explicit action for verified accounts, subject to the feature being enabled, an available AI package allowance and server spending limits. Saving or synchronising a photo does not request recognition. Before requesting a new analysis, the App explains that one AI package unit will be used and the selected processed photograph will be sent for AI processing. Reading an existing result does not start a new analysis.

For this action, our server prepares a separate copy of the selected photograph with its longest edge at most 1024 pixels, removes image metadata and verifies private access and integrity. The app-managed original is not sent to the AI provider. The copy retains visible content, including any people, surroundings or readable labels; removing metadata does not anonymise what is visible in the image. This copy is transmitted in the request, without creating a public photo URL. The request also includes the task and language, but excludes account identifiers, private file paths and inventory notes.

The provider returns tentative identification and field suggestions. The App stores the request and result privately and lets you review, edit and apply suggested fields before saving an inventory entry. Recognition does not automatically create or modify tackle records. Recognition may be inaccurate and cannot establish a product's authenticity or exact specifications from appearance alone. External AI providers remain disabled in the current configuration; this section describes the separately supported flow when enabled.

### 2.8. Optional fish photo recognition

Fish photo recognition is a separate explicit action for a verified account, using one selected photograph of one fish. Before a new analysis, the App explains the one-unit AI package charge and the data sent. Reading an existing result is free of a new analysis charge. The server prepares the same private, metadata-cleaned copy with its longest edge at most 1024 pixels described in section 2.7; the app-managed original is not sent. If you provide a reference object description and its known length, these are included with the image, task and language. Descriptions and visible image content may contain personal information; neither is made anonymous merely by removing metadata.

The result contains tentative species identification, alternatives and approximate length or weight ranges when the image supports them. A known-size reference does not guarantee a reliable measurement. The App stores the request and result privately; you review and correct them before explicitly confirming a local result. Your entered actual measurements are kept separate from AI estimates and are not included in this image-analysis request. Confirmation does not automatically create a catch or fishing session. Species suggestions do not establish the legality of a catch. External AI calls remain disabled in the current configuration.

### 2.9. Local fishing sessions

Starting a fishing session stores its identifier, start time, place name, any selected waterbody and approximate point, optional target species and method, and a copy of available cached environmental information and an existing recommendation. Missing information remains unknown. You can start with a manually entered place name without granting location access. Completing the session records its end time and duration; it does not by itself establish catch counts or request an AI summary.

During an active session, bite, bait-change, catch and spot-change marks store their identifiers, device-clock times and the recorded approximate place or an explicit unknown place. Each catch mark also contributes one bite mark; these are recorded marks, not a confirmed number of fish. A later permitted device-location result can refine its own spot-change mark, while earlier marks keep their recorded place. Cancelled marks remain locally identified as cancelled and do not contribute to the counters.

Catch details can be entered during or after a session. They may include a species, an explicitly entered catch time, quantity and separate retained/released/unknown counts, a group total weight, individual actual measurements, notes, selected tackle and optional private photographs. Unentered facts remain unknown; missing marks or photographs do not establish zero bites or zero fish. Tapping the catch button first saves one mark and offers photography; cancelling or skipping the camera keeps that mark. Saving details does not create another mark. A ready, privately saved fish-recognition result can be explicitly linked as a separate AI estimate with its source and review provenance; this does not copy estimates into actual measurements or start another analysis. Deleting a catch requires confirmation, excludes it from counters and retains its cancelled history; it does not automatically delete its photographs. Shared-photo checks preserve images referenced by another tackle item, catch or fishing-place record during automatic cleanup. Server checks cover links already synchronised to the account; local-only photographs and links are not known to other devices. Explicitly deleting a photograph remains a separate action and does not erase the entered catch measurements and history.

Guest fishing-session records remain on the device. For a signed-in account, private session records, marks, catch details, source snapshots and historical automatic-completion information are synchronised to our server through the persistent offline queue. Recorded place information may include approximate coordinates; this is private account history, not public location sharing. Starting or completing a session does not call an external AI provider. Photographs are uploaded only through the existing explicit cloud-upload and quality-selection flow; synchronising text and measurements does not itself upload local image files.

Account-owned records and pending changes are kept locally at sign-out or session expiry and become available again only after sign-in to that same account. Guest records are transferred only with your approval; declining transfer removes the guest records. The account has one active session. If local and cloud active sessions differ at authorisation, you choose which to continue; the other is completed and both histories are kept. Independent catch-field changes are merged; conflicting values or deletion versus editing require your choice, retaining the unresolved changes. If the same session is completed on multiple devices, the first completion accepted by the server remains canonical, including any associated automatic-completion information. Alternative local records are retained privately rather than silently discarded; related marks are not retimed or deleted to fit that completion. A local record is not a confirmed cloud backup until synchronisation succeeds. The session feature does not contribute private records to shared fishing-pressure aggregates.

### 2.10. Optional fishing-place photo analysis

Taking a new place photograph can start or continue a local fishing session. Taking, saving or uploading that photograph does not itself request AI analysis. A new place-photo analysis is a separate explicit action for a verified account, subject to the enabled feature, available AI package allowance and server spending limits. Before submitting, the App explains the one-unit charge and the information sent. Reading a stored result does not start another paid analysis.

For an analysis, the server prepares a private, metadata-cleaned copy with its longest edge at most 1024 pixels, as described in section 2.7. Visible people, surroundings and text can still contain personal information. The request includes the task, language, a description of the image's A1–C3 frame grid and, when available, limited waterbody and depth context. This context can include country, waterbody type and area, reported or modelled depth ranges/statuses, source references replaced by request-local aliases, and freshness information. It excludes account identifiers, persistent photo and waterbody identifiers, place names, coordinates, original source URLs, session history and tackle notes. The photograph is sent in the request without a public photo URL. On supported Android cameras, a fresh location fix and camera orientation for the exposure can be saved with the photo on your device for alignment. That calibration is not uploaded. If casting zones are available, the same one-unit analysis also sends estimated outlines relative to the frame, depth and distance ranges, and the available fishing method and target species. The provider can select from these supplied zones.

The result separates visible observations from tentative assumptions. Frame cells do not establish coordinates, distances or depths, and the analysis does not confirm fish presence or lawful access. Requests and results are stored privately; opening an existing result does not reanalyse the photograph. Leaving an account clears the local analysis cache while keeping the separately retained local fishing-session records described in section 2.9. External AI calls remain disabled in the current configuration.

### 2.11. Foreground automatic fishing completion

The device-local automatic-finish setting is enabled by default and can be disabled in settings. While the App is open in the foreground and an active fishing session has a supported, reliably identified original waterbody contour, the App can observe already-permitted fresh device positions. It compares distance from that mapped contour with the reported position uncertainty. The departure distances are 1 km for lakes and reservoirs, 2 km for rivers and 5 km for seas or oceans; a missing or unsupported complete contour leaves manual completion available.

Automatic completion requires 30 minutes of continuously observed departure. Moving the App out of the foreground, returning near the waterbody, losing location access or reaching a gap of 60 seconds without a fresh valid position resets the observation period. This feature does not request background location permission, start a location foreground service or use last-known positions to fill gaps. It does not collect a route history or send these sensor positions to the server.

The first observed departure time is stored separately as an approximate departure, while the session end time is the later confirmation time. The private local completion record stores distance, reported uncertainty, observation/confirmation times and the mapped contour's source and revision, rather than the sensor coordinates. Missing bite or catch records still do not establish zero fishing results. Automatically completed sessions and their recorded facts remain available in local history under the same account and guest-transfer rules as section 2.9.

### 2.12. Recommendation feedback

You may optionally mark an individual recommendation as helped, did not help or not tried, and change that response. We keep the response privately with your account and the specific verified advice. The advice text is encrypted on our server. Your choice is saved on the device for offline use and synchronised with your account. Leaving the account retains owner-isolated feedback and unsent choices on that device; another account cannot access them. If devices supply different answers, both choices are retained locally until you choose which answer to synchronise. Feedback does not automatically follow from a catch, start an AI request, consume an AI unit or disclose the response to an external AI provider.

### 2.13. Personal history for recommendations

When personalised external AI recommendations are enabled, our server selects up to eight completed fishing sessions from your synchronised private history. The restricted projection may include dates and duration, whether a session concerns the same waterbody, known local month and time of day, saved forecast values, target and recorded fish species, fishing method, tackle categories and recorded catch quantities with unknown quantities kept separate. It also includes whether a catch photo is linked to the session. For personalisation, a completed session without a catch photo is treated as negative experience; this does not establish that no fish were caught or that a particular recommendation was tried. Later changes to catch records or photo links can change that classification.

The AI provider receives temporary references instead of persistent session identifiers. The projection excludes personal coordinates, place names, account identifiers, notes, photo identifiers and photo content. A local catch photo can count without uploading its image. Only records already synchronised with your account can be selected by the server. This selection does not automatically submit an AI request, change your recommendation feedback or make your history public.

### 2.14. No-bite analysis

During an active fishing session, you may explicitly request alternative fishing advice. When the fishing screen is visible, the App may ask once after an hour if you have not pressed the bite button. The local question does not call an AI provider or spend an AI unit. A new analysis requires your confirmation and uses one AI unit; reading a completed result is free. This flow makes no automatic paid AI requests and does not add a separate applied-advice tracker.

Your current selected waterbody and point may be sent to our server to collect the relevant environmental facts. When enabled, this analysis sends only a restricted projection of registered session events and elapsed time, known fishing method and target species, available environmental and waterbody facts and available tackle. Registered events do not establish that no real bites or catches occurred, or that advice was tried. Personal coordinates, place names, notes, photographs and persistent session identifiers are excluded from the AI disclosure. The server encrypts the input and completed result. The App keeps the request key and dated result locally under your account; another account cannot read or send those records. A request with uncertain delivery is reconciled using its existing key rather than automatically starting a new paid analysis. Completed results remain dated records after the session ends.

### 2.15. Voluntary contribution to shared fishing assessments

Participation is a separate account setting, off by default. If you enable it, we may prepare private observations from your existing synchronised fishing sessions and catch records for shared waterbody assessments. No additional fishing-time or catch-completeness questionnaire is required. The observations contain recorded catch times, known waterbody and species, known method and tackle categories, quantities and recorded retained/released/unknown outcomes. Session duration is not verified fishing effort, and an empty journal or missing catch photos do not establish zero catch.

These observations are encrypted on our server and are not sent to external AI services or exposed as individual records to other anglers. Personal place names, coordinates, notes and photos are excluded from the observation projection. Shared assessment output remains disabled until suitable aggregation and privacy safeguards are established.

You can withdraw participation in your profile at any time. Offline changes take effect when synchronised. Withdrawal removes the content of your observation contributions from the preparation flow; minimal versioned deletion markers support recalculation. Your private fishing journal remains available to you. Corrections and deletions replace or withdraw the corresponding contribution rather than adding another catch. A stale device cannot automatically enable participation after a newer withdrawal.

## 3. Guest Mode

FishTactix provides functionality that can be used without creating an account.

Certain information may be stored locally on your device in guest mode.

Creating an account enables additional functionality, including synchronisation between devices.

Existing guest records are transferred to your account only with your approval.

## 4. How We Use Your Information

We process information for the following purposes:

- Providing and maintaining application functionality;
- Authenticating users and protecting accounts;
- Providing fishing forecasts and recommendations;
- Displaying maps, weather and waterbody information;
- Saving and synchronising user preferences and records;
- Responding to support requests;
- Diagnosing technical problems;
- Preventing abuse, fraud and unauthorised access;
- Complying with applicable legal obligations.

We do not sell personal information.

## 5. Artificial Intelligence and Automated Recommendations

FishTactix uses computational models to generate fishing activity estimates and recommendations.

These estimates may be based on biological information, historical fishing observations, environmental conditions and statistical models.

Fishing forecasts are approximate and do not guarantee fishing success.

Where external AI services are enabled, information necessary to generate recommendations may be processed by approved AI service providers.

The AI processing system is designed to minimise disclosed information and exclude unnecessary personal identifiers, contact information and precise personal coordinates.

The private photo-storage flow described in section 2.5 does not send photos to AI services. Tackle photo recognition uses the separate explicit flow in section 2.7 when enabled. Personal-history processing uses the restricted flow in section 2.13, and no-bite analysis uses section 2.14, when enabled. Other AI processing of photographs or user-generated content requires a separately supported disclosure flow before introduction.

## 6. Third-Party Services

FishTactix uses external service providers to support application functionality.

These may include:

- **Google Sign-In:** account authentication when you choose Google sign-in. Google processes the sign-in interaction and associated account, device and network information. FishTactix receives the information needed to authenticate your account; we do not receive your Google password.
- **Android location services, including Google Play services where available:** when you grant location permission and use a location-based feature, the App requests a position from the device's configured location provider. That provider may process location, device and network information according to your device settings. FishTactix requests approximate location for local environmental information; you can disable location access in device settings.
- **Google Maps Platform (Routes API):** route information and estimated travel times. Requests from our server include the route's origin and destination coordinates and selected travel mode. These coordinates may include your location or a place you select. We do not include your FishTactix account details in route requests.
- **Geoapify:** place search, nearby address information, time zone lookup and trip route calculation when you explicitly request these features. Requests from our server include your search text and optional result language, or the selected point's latitude and longitude for reverse geocoding and a separate time zone lookup. Trip routing requests include the selected origin and destination coordinates and driving mode. Geoapify receives our server's network address. We do not include FishTactix account identifiers or other account details in these requests.
- **OpenFreeMap:** map styles, tiles, fonts and related map resources requested directly by the App. These requests disclose the device's network address and requested map areas or tile identifiers, which can indicate the area you are viewing or downloading.
- **MET Norway:** weather forecasts and environmental alerts. Forecast requests from our server include the requested location rounded to two decimal places. Alert feeds are retrieved for geographic coverage and filtered by FishTactix. We do not include your account details in these requests.
- **Finnish Meteorological Institute (FMI):** weather forecasts and environmental alerts. Forecast requests from our server include the requested location rounded to two decimal places, the forecast time and requested weather parameters. We do not include your account details in these requests.
- **NASA POWER:** historical weather data used to estimate surface water temperature. Requests from our server include a location rounded to one decimal place, a date range and requested weather parameters. We do not include your account details or precise personal location in these requests.
- **Global Biodiversity Information Facility (GBIF):** published fish occurrence information. Requests from our server include the geographic boundary of a selected waterbody and fish-related search filters, rather than your account details or catch records.
- **OpenAI and Anthropic, when external AI features are enabled:** OpenAI is the selected primary AI provider and Anthropic the selected fallback provider. Requests may include minimised environmental facts, waterbody context, language, selected fishing preferences and recommendation parameters needed for the requested feature. A supported restricted tackle projection may include only category, quantity, length and weight with request-local references; names, free-text attributes, notes, photographs and persistent inventory identifiers are excluded. The disclosure system excludes account identifiers, contact details, authentication secrets and precise personal coordinates. No-bite analysis uses the restricted active-session projection in section 2.14 after your explicit confirmation. The supported personal-history projection in section 2.13 is limited to eight completed sessions with temporary references and no personal coordinates, place names, notes or images. Personal photographs and other user-generated content require a separate supported disclosure flow before they can be sent. These services are not called simply because you open the App.
- **Sentry, where error reporting is enabled:** application errors, stack traces, application/operating-system versions and other diagnostic metadata. FishTactix applies filtering and disables default personal-information collection; mobile screenshots, view hierarchy and user/request attachments are not included. Direct diagnostic connections also expose network metadata to the receiving service.
- **Hosting infrastructure and email delivery:** our hosting infrastructure processes information stored or transmitted through the service, including account information, private processed photos and thumbnails when you request cloud upload, and network/security metadata. Account messages are sent through our operated mail infrastructure and delivered to your email provider; delivery involves your email address and message content, such as verification or password-reset instructions.

For server-to-server requests, the provider normally sees our server's network address, in addition to the request parameters described above. For direct connections from your device, such as map resources, Google sign-in or enabled error reporting, the provider can receive your device's network address and technical connection metadata. A geographic query may reveal a place of interest even when it does not contain your name or account identifier.

Reference datasets imported into FishTactix, such as FishBase, HydroLAKES, OpenStreetMap extracts and Finnish Environment Institute (Syke) depth data, are distinct from the live requests described above. Using these local datasets does not by itself send your account information or fishing records to their publishers.

These providers may process information necessary to deliver their respective services.

Their processing is also subject to applicable contractual obligations and their own privacy policies.

We disclose information only where necessary for the relevant functionality, service operation or legal obligations.

## 7. Legal Basis for Processing

Where applicable data protection laws, including the General Data Protection Regulation (GDPR), apply, we process personal information on the following legal bases:

- Performance of a contract or provision of requested services;
- Your consent, where consent is required;
- Legitimate interests in maintaining, securing and improving the service;
- Compliance with applicable legal obligations.

You may withdraw consent at any time where processing is based on consent. Withdrawal does not affect the lawfulness of processing carried out before withdrawal.

## 8. Data Storage and Security

FishTactix uses local device storage and server-side infrastructure to provide its services.

We implement technical and organisational security measures designed to protect information against unauthorised access, loss, alteration and disclosure.

These measures include:

- Encrypted network communications;
- Secure authentication and access controls;
- Password hashing;
- Session and token management;
- Restricted administrative access;
- Data minimisation;
- Security monitoring.

No method of electronic storage or transmission can guarantee absolute security.

## 9. Data Retention

Account information and associated user records are retained for as long as necessary to provide the requested services or fulfil legitimate legal and operational purposes.

When information is no longer required, it is deleted or anonymised in accordance with applicable retention procedures.

Certain information may be retained where necessary for security, fraud prevention, legal obligations or the resolution of disputes.

For private server photos, a logical deletion first removes access to the record. Physical removal of the processed photo and thumbnail is performed through retryable cleanup; storage remains occupied until those files are removed. Interrupted uploads can also retain a storage reservation until recovery completes. This does not establish a retention period for local originals or promise immediate removal of every physical copy.

## 10. Account and Data Deletion

You may request permanent deletion of your FishTactix account by contacting our privacy support address. Where your App version provides an account-deletion option, you may also submit the request through the account settings.

Account deletion requires verification to protect against unauthorised requests.

The standard cancellation period is 14 days. Signing in during this period cancels the scheduled deletion request.

After the cancellation period, your account and associated personal information are deleted, except where retention is required or permitted by applicable law.

You may also request account deletion without using the App by contacting our privacy support address or visiting our account deletion page.

**Account deletion page:** https://fishtactix.com/delete-account

Uninstalling the App does not automatically delete information stored in your online account.

## 11. International Data Transfers

Some service providers may process information outside your country of residence.

Where required by applicable law, international transfers of personal information are subject to appropriate data protection safeguards.

## 12. Your Privacy Rights

Depending on your jurisdiction, you may have the right to:

- Access your personal information;
- Correct inaccurate information;
- Request deletion of personal information;
- Restrict certain processing activities;
- Object to processing;
- Request data portability;
- Withdraw consent;
- Submit a complaint to a competent data protection authority.

To exercise these rights, contact us using the privacy contact details provided in this Policy.

We may request appropriate verification of your identity before processing certain requests.

## 13. Children's Privacy

FishTactix processes children's personal information only where permitted by applicable law and subject to applicable consent requirements.

Where parental or guardian consent is legally required, the relevant services may not be used without that consent.

If we become aware that personal information has been collected unlawfully from a child, we will take appropriate measures to delete that information.

## 14. Changes to This Privacy Policy

We may update this Privacy Policy to reflect changes in application functionality, data processing practices, service providers or legal requirements.

The latest version will be available on our website.

Where required, we will provide additional notice of significant changes.

## 15. Contact Information

For questions, privacy inquiries or requests concerning your personal information, please contact:

**FishTactix**

Website: https://fishtactix.com

Email: support@fishtactix.com

Data controller: Karabylo Volodymyr
