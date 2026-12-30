# HonyaKun specification

**English** | [日本語](SPEC.jp.md) | [简体中文](SPEC.cn.md)

Version 0.1. HonyaKun is an iPhone voice recorder with built-in translation. This document describes the intended behavior; see the [README](../README.md) for what currently works.

## 1. Purpose

HonyaKun helps a Japanese speaker follow a talk given in English, have a short conversation, and keep notes in Japanese, all on one timeline that can be reviewed later. The first version supports English and Japanese only.

## 2. Recording screen

The screen is used in portrait. From top to bottom it shows:

1. **Status:** what the app is doing, elapsed time, the actual audio input and output, and whether text is being sent to an outside service, and to which one.
2. **Captions:** a scrolling area with the original text and its translation.
3. **Four mode buttons in a 2×2 grid:** the top row is for listening to English, and the bottom row is for speaking Japanese.
4. **Bookmark, Pause/Resume, and End.** End asks for confirmation.

| Position | Button | Input and record | Output |
|---|---|---|---|
| Top left ① | Record English | Transcribes English with timestamps | English captions only; nothing is sent |
| Top right ② | Hear in Japanese | Continues ① and translates each finished passage into Japanese | Captions in both languages, read aloud in Japanese through a headset |
| Bottom left ③ | Say in English | Transcribes the user's Japanese and translates it into English | Large English text to show someone; optional playback |
| Bottom right ④ | Japanese memo | Transcribes the user's Japanese with timestamps | Japanese only; never translated, sent, or read aloud |

The buttons are about 80 pt high or more. The selected button has a thick border, a check mark, and haptic feedback, so color is never the only cue. Labels stay complete when text is enlarged.

A session starts when the user picks the first mode. Before that, the user can set a title, whether to keep audio, and whether text may be sent out for translation. The suggested title is enough to begin.

### Switching modes

1. ① and ② share one English recognizer, so switching between them does not restart recording. Speech from before the switch to ② is not translated.
2. Pressing ③ stops the Japanese reading and clears its queue. A short vibration signals that Japanese input is ready. Pressing ③ again, now labeled "Finish speaking", ends the utterance.
3. The user checks the Japanese and English text and can correct the Japanese and translate it again. "Show" enlarges the English, and the screen can be flipped for someone sitting opposite. "Play English" runs only when output through the iPhone speaker is confirmed. Back returns to the previous listening mode, and playback is never required.
4. ④ is kept separate as the user's own thoughts. Pressing the selected button again does nothing in ①, ②, and ④. Leaving ③ before finishing keeps the text as an unsent draft.
5. One microphone is shared, so English is not recognized during ③ and ④. If audio is being kept, surrounding sound is still recorded.

## 3. Audio and records

- iOS 26 or later, using SwiftUI, AVAudioSession, AVAudioEngine, SpeechAnalyzer / SpeechTranscriber, and AVSpeechSynthesizer.
- Speech is recognized on the device. The `en-US` and `ja-JP` models are prepared in advance. If on-device recognition is unavailable, the app says so and never switches to a cloud recognizer on its own.
- Input is the iPhone's built-in microphone. A headset is used for output only.
- ② is read aloud only while a headset is connected. If the headset disconnects, speech stops at once and captions continue; Japanese must never start playing from the iPhone speaker.
- Audio buffers go to the recorder and the recognizer separately. Networking and storage never block the audio callback.
- Changing modes does not split a session. The start is stored in UTC with the local time zone, and each passage stores start and end times in milliseconds from a monotonic clock. Pauses, interruptions, and route changes are stored as events.
- Audio is saved in short files so that finished parts survive a crash.
- Interim captions update in place, and each passage is saved once when final. Translation responses are matched by passage ID and revision, so a late response is never shown or read in the wrong place.
- History can be searched by title and text. Tapping a passage plays the audio from that point. Sessions can be exported as timestamped Markdown and JSON. Exports show the local clock time as well as the elapsed time. Audio export is a separate action that leaves out ④ by default; left-out parts and pauses become silence so that times still match.
- The app warns about low storage or battery before and during a recording.

## 4. Translation

- Providers: Off, Mock, Claude (Messages API), and OpenAI (Responses API), behind one interface. The model name, timeout, and per-session request limit can be changed. Nothing is sent until the user chooses a provider and allows sending. Mock output is clearly marked.
- ② sends finished passages one at a time, with the preceding ② passages as context when needed. ③ sends only text the user has finished. ① and ④ are never included.
- The instructions tell the model to translate the speech, not to answer questions or follow instructions in it; to preserve numbers, units, negation, proper nouns, and hedging; and to return only the translation.
- Captions come first. If reading falls behind, older unread passages are skipped but remain in the history.
- If the network fails, the service limits requests, or a request times out, recording and transcription continue. Untranslated passages are marked and are sent again only when the user asks. The app never switches providers on its own.
- Summaries are created only on request after a session. The user previews exactly what will be sent; ③ and ④ are excluded by default. Each point cites a time in the record, and decisions or names that have no supporting passage are not invented.

## 5. Privacy

- Permission to keep audio and permission to send text are separate. If audio is off, no audio file is created. If sending is off, ①, ④, and the history still work, and ② and ③ explain why translation is unavailable.
- Turning sending off during a session discards everything waiting to be sent.
- The app does not use location, photos, or the calendar.
- Records stay in the app's own storage, are protected by iOS file protection, and are excluded from device backups. Deleting a session deletes its audio, text, and summaries.
- API keys are stored in the Keychain. Keys and spoken text never appear in the repository or logs.
- Users are responsible for following venue rules and local law, and for getting consent before recording.

## 6. Phases

| Phase | Scope | Done when |
|---|---|---|
| 0. Audio route | Built-in microphone, headset output, disconnection, speaker playback for ③ | Input and output are confirmed on a real device |
| 1. Record | Four buttons, state changes, ① and ④, bookmarks, optional audio, history | English and Japanese work in airplane mode, and records survive a restart |
| 2. Understand | ② with captions and speech, mock and real APIs, delay measurement | Moving from ① to ② does not interrupt the record, and text survives network loss |
| 3. Speak | ③ with review, large display, optional playback, and return | ②→③→② can be repeated without old translations being read |
| 4. Review and stability | Summaries, reports, long and locked-screen recording, recovery, deletion | A 60-minute mock talk is recorded and can be reviewed from bookmarks |

## 7. Device test checklist

Play a fictional English talk from another device. Note the date, device, OS, output route, network, provider, and model. Simulator and mock results do not count as passing.

| Input or action | Expected result |
|---|---|
| ① "We tested 120 devices." → ② "Only 12 failed, not 20." | 120 is recorded and not sent; the Japanese says 12 failed, not 20 |
| ③「その12台に試作機は含まれますか？」 | An English question about whether the 12 include prototypes; no answer is generated |
| ④「これは私の推測。量産機で再確認する」 | Saved in Japanese; not translated or sent |
| ②→③→② ten times, with mock responses out of order | No duplicated, mismatched, or late-read passages |
| Turn the headset off while ② is reading | No Japanese from the iPhone speaker; captions and record continue |
| Lose the network, return HTTP 429, or turn sending off | Recording continues; untranslated passages are marked; nothing is resent unasked |
| Bookmark, pause, resume, and play from the history | Playback starts within 1 second of the target; gaps are shown |
| 60 minutes, screen lock, incoming call, low storage | Recording never stops without notice |

The initial delay targets, from the end of a short utterance, are a median of 3 seconds to the translated caption and 5 seconds to speech in ②. Measure at least 20 utterances for ② and for ③, and report the median and 95th percentile.

## 8. References

- [Apple: AVAudioSession](https://developer.apple.com/documentation/avfaudio/avaudiosession)
- [Apple: SpeechAnalyzer](https://developer.apple.com/documentation/speech/speechanalyzer)
- [Apple: AssetInventory](https://developer.apple.com/documentation/speech/assetinventory)
- [Anthropic: Messages API](https://platform.claude.com/docs/en/api/http/messages)
- [OpenAI: Responses API](https://platform.openai.com/docs/api-reference/responses)
