# Media Scenario Sources

## Contract

The Media Feature uses fixed local fixtures and public HTTPS demonstration
sources through `LocalMediaScenarioRepository`. These sources demonstrate real
engine behavior without defining a production content backend. Deterministic
tests use local assets; network availability and platform decoding require fresh
runtime evidence and remain `Unknown` when not executed.

No source may receive an account, token, device identifier, advertising ID,
location, contacts, or user input. A derived product must replace public demo
sources with operator-controlled sources before claiming production service
availability.

## Registered Sources

| Scenario | Source | Purpose and provenance |
| --- | --- | --- |
| Article images | `assets/images/onboarding/*.jpg` | Licensed Unsplash photographs recorded in `assets/images/onboarding/README.md` |
| Local video | `assets/media/admin9_video_fixture.mp4` | Repository-generated H.264/AAC test pattern; generation recorded in the asset README |
| Network MP4 | `flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4` | Flutter documentation fixture |
| HLS VOD | Apple BipBop example playlist | Public HLS developer example; external availability is not deterministic evidence |
| HLS live | Unified Streaming stable live demo | Public playback demo; external availability is not a service guarantee |
| Local audio | `assets/media/admin9_audio_fixture.m4a` | Repository-generated AAC chord fixture; generation recorded in the asset README |
| Live audio | Radio Paradise AAC stream | Public listener stream; replace before production delivery |

The article and its images, local MP4 and local AAC are bundled. Limited mode
excludes every external URL from the video choices and the native audio queue.
The same policy applies to a direct route and to fullscreen video. Full mode
allows the HTTPS demonstration sources. An external host may receive the client
IP address and a media request when its video is opened or the native player
prepares an audio queue containing that host's stream.

The App registers the system audio service once at startup so a background
media browser can receive an empty directory before the UI opens. Opening an
allowed audio page creates the playback handler and player. If registration
fails, restarting the App starts a new registration. Media-source failures can
be retried on the page. A warm deep link retains the previous consent decision
until the preferences read completes.

After leaving the audio page, the service enforces the current access mode for system play,
seek and track changes. Withdrawal invalidates loads already in flight, removes
online tracks and their metadata, and allows subsequent playback of the bundled
fixture. If preparation of the replacement queue fails, system controls must
remain unable to resume the old stream.

## Android acceptance on 2026-11-29

The M2007J22C running Android 11 used an isolated debug build based on
`7010154`. Before consent, Android reported an inactive media session with an
empty queue and no metadata. After consent, Radio Paradise continued playing after leaving the audio page
and sending the app to the background with the Android Home key. Android media-session commands paused and resumed the
stream with the screen off. Withdrawing consent from Settings changed the
native queue from two items to one paused local track. The system next-track
command left that queue intact, and the system play command started the
bundled AAC. A subsequent pause reported 2.293 seconds of local playback.

With the updated startup registration, a native Android MediaBrowser in a
separate process started the service from a cold process and received an empty
root directory before the main activity opened.

Injecting a raw pause key with `adb shell input keyevent 127` while the
screen was off produced an Android input-dispatch timeout with no focused
window. The original `7010154` build reproduced the same ANR on the same
phone. The successful screen-off controls above used Android media-session
dispatch.

The deterministic handler test separately holds an online load open until
after withdrawal and completion of the replacement queue. The device had its lock screen disabled. Lock-screen UI, physical headset
buttons and iOS playback remain unverified in this run.
