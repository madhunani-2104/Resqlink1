# ResQLink Android Real-Device Test Checklist

Use this checklist with a release APK on physical Android hardware. A passing
automated test or successful APK build does not verify camera, microphone, GPS,
Android permission dialogs, backend delivery, or device-to-device mesh behavior.

## Test setup

- [ ] Record APK version, build date, device model, Android version, and test date.
- [ ] Install the release APK on at least two physical Android devices.
- [ ] Use separate test accounts: one regular user and one rescue-team/admin
  account. Do not use real emergency contacts or personal media.
- [ ] Confirm the app's API base URL points to the intended backend. The default
  is `https://resq-backend-zgnr.onrender.com/api`.
- [ ] From a network that the phones will use, check
  `https://<backend-host>/api/health` and record the result.
- [ ] Confirm the backend is configured with a database and upload storage that
  are safe for test data; remove test records/files afterward if appropriate.
- [ ] Start with app permissions denied or reset, then repeat important flows
  with permissions granted.

## Runtime permissions

- [ ] **Camera:** Start SOS photo capture. Confirm Android requests camera access
  and that Allow permits capture.
- [ ] **Camera denial:** Deny once, retry, and confirm the app explains the
  permission and does not crash. Permanently deny, then confirm the Settings
  route works.
- [ ] **Microphone:** Start SOS recording and chat voice recording. Confirm
  Android requests microphone access and recording starts only after Allow.
- [ ] **Microphone denial:** Deny and retry both SOS and chat recording. Confirm
  the app gives a useful message and does not claim that a recording was saved.
- [ ] **Location:** Send SOS with precise location allowed and GPS enabled.
  Confirm a valid location appears for responders.
- [ ] **Location denial:** Deny location, then send SOS. Confirm SOS can still be
  recorded/sent without coordinates and the UI does not show a fabricated
  location. Repeat with GPS disabled.
- [ ] **Media/document access:** Choose an image and an audio file through the
  attachment picker. Confirm the system document picker grants access without
  requiring broad photo/video/audio library permission. Verify Cancel is safe.

## SOS photo capture and preview

- [ ] Open SOS and capture a photo using the device camera.
- [ ] Confirm the captured image is previewed in the SOS form.
- [ ] Remove the photo and confirm the preview clears; capture another photo.
- [ ] Submit an SOS with the photo and verify the backend's SOS record contains
  the photo evidence marker/payload in `notes`.
- [ ] Confirm the SOS and photo evidence are visible to the authorized responder
  workflow, not merely in the sender's local screen.
- [ ] Repeat with camera permission denied and with camera capture canceled.

## Audio recording, playback, and attachment

- [ ] Record a short SOS voice note, stop, and confirm duration/attachment UI.
- [ ] Play the SOS preview and confirm audio comes from the device speaker or
  selected audio route; stop playback and discard the recording.
- [ ] Record a chat voice message long enough to exceed the minimum send
  duration, then play it before sending if the UI offers that flow.
- [ ] Send a voice message and confirm it is attached to the outgoing chat.
- [ ] Use the document picker to choose an existing supported audio file and
  confirm it can be attached and played by the receiver.
- [ ] Test a canceled, empty, unsupported, or over-limit file and confirm a
  visible failure rather than a false success.

## Backend photo/audio upload and retrieval

- [ ] Sign in and attach a test JPEG/PNG and a supported audio file in chat.
- [ ] Confirm the backend accepts `POST /api/mesh/files` and returns file ID,
  name, MIME type, size, and download path.
- [ ] Confirm the sender's message is accepted by `POST /api/mesh/message`.
- [ ] On the second device, receive the attachment, download it through
  `GET /api/mesh/files/:fileId`, and open/play it.
- [ ] Confirm the files exist in the configured backend upload storage and are
  associated with the expected message. Do not treat a local/mesh-only message
  as proof of backend upload.
- [ ] Verify unauthorized access to a test attachment is rejected.
- [ ] Verify a file over the backend's 5 MB limit and an unsupported
  extension/MIME type produce a clear failure.

**Implementation note:** Chat attachments use the backend mesh-file upload
route. SOS photo/audio evidence currently travels as base64 data embedded in the
SOS `notes` field and is stored with the SOS record; it is not a separate
multipart file upload. Confirm the encoded evidence is present in the backend
record. The backend JSON request limit is 10 MB, so keep test payloads within
that limit.

## Chat, SOS delivery, and mesh

- [ ] With both devices online, sign in as separate users and send text in both
  directions. Confirm the receiving device gets the message and sender identity.
- [ ] Send a chat image and audio attachment as described above; verify receiving
  device preview/open/playback.
- [ ] Send an SOS from the user device. Confirm backend acceptance, responder
  alert delivery, severity/location/evidence, and status updates.
- [ ] Confirm an SOS is not reported as backend-delivered when the backend
  rejects or cannot confirm it. Check the app's offline/queued messaging.
- [ ] With both devices physically nearby, test BLE/Wi-Fi Direct discovery and
  message relay. Confirm the receiving device gets a mesh message/SOS without
  relying on the web simulation or server socket.
- [ ] Repeat with internet disabled but radios enabled, then restore internet
  and verify queued synchronization/deduplication.
- [ ] Move devices out of range and back into range; verify reconnect/retry
  behavior and no duplicate SOS/message.
- [ ] Test Bluetooth, Nearby devices, and any location permissions requested by
  the actual mesh flow. Record device/Android-version-specific restrictions.

## Login, registration, navigation, and existing flows

- [ ] Register a new test user with valid data; verify backend creation and
  subsequent login.
- [ ] Try invalid credentials, duplicate registration, invalid form fields,
  offline backend, and expired authentication. Confirm useful error handling.
- [ ] Log in as user and rescue-team/admin; verify role-appropriate screens and
  navigation, logout, and relogin.
- [ ] Smoke-test map/location, profile, emergency contacts, settings, and
  responder screens used in the test roles.
- [ ] Rotate the device, background/resume the app, and repeat SOS/chat entry
  points. Confirm no lost state, stuck recording, or crash.

## Backend connectivity and error handling

- [ ] Verify the health endpoint from the phone's network before authenticated
  tests.
- [ ] Test backend unavailable, slow response, invalid credentials, expired
  token, HTTP validation error, upload rejection, and interrupted upload.
- [ ] Confirm each failure is visible and does not display a success-shaped
  result. Confirm recoverable SOS data remains queued if the UI says it does.
- [ ] Check backend logs/database/upload storage for test requests and remove
  test data if required. Redact tokens and personal data from logs/screenshots.

## Test record

For each checkbox, record **PASS**, **FAIL**, or **BLOCKED**, plus device/OS,
network, time, and a short observation. Attach redacted screenshots or backend
request IDs when useful. A real-device run is complete only after the hardware,
backend, and (for mesh) second-device cases above have been exercised.

## What automation can and cannot verify

- Existing Flutter tests cover model/mesh-packet behavior, SOS/location data
  handling, selected widget rendering, and other platform-independent logic.
- Existing backend tests cover auth/SOS/mesh handlers, upload type/size
  validation, and other server-side behavior with test fixtures.
- Automated tests do **not** prove Android camera/microphone/GPS permission
  prompts, physical sensor operation, actual production upload/storage,
  notification/carrier delivery, or Bluetooth/Wi-Fi Direct communication
  between phones. Those require physical-device testing; mesh delivery requires
  at least two devices.
