# Meetlog

Meetlog is a small macOS menu bar app that turns a meeting into a text file, on your Mac only.

It starts recording by itself when a meeting app starts to use the microphone, and stops when the
meeting ends. Then it writes the transcript. Each line has a time and a label: "Me" for your microphone,
"Others" for everyone else in the meeting.

Please check that recording is allowed where you are, and by your employer, before you use Meetlog.

## Which apps start a recording

Microsoft Teams, Zoom, Slack, Chrome, Arc and Firefox. A browser starts a recording for any site that
uses the microphone, not only for meetings. "Others" is then the sound of every tab, not only the meeting.

Meetlog records one app at a time.

To end a recording early, choose **Stop Recording** in the menu. The same call is not recorded again.

If you mute yourself inside the meeting app, what you say may still be recorded as "Me", because some
apps keep the microphone open while you are muted.

## The transcript

- Transcripts are saved in the `Meetlog` folder in your home folder. **Open Transcripts Folder** in the
  menu opens it.
- English is the only language.
- The text is written after the meeting. To read it during the meeting, choose **Show Live Transcript**.
- If you quit Meetlog during a meeting, it writes the transcript the next time it opens.
- Headphones give cleaner "Me" lines. With speakers, the microphone also hears the other people.

## Privacy

Meetlog sends nothing anywhere. The audio stays on your Mac and is deleted after the text is saved.
macOS downloads Apple's speech model once, and the transcription then runs on your Mac.

Meetlog only listens. It does not mute your call or change your sound settings.

## Permissions

macOS asks for two permissions:

1. **Microphone**, when Meetlog opens for the first time.
2. **System audio recording**, when the first meeting starts. Meetlog uses it only for the sound of the
   meeting app.

You can change both in System Settings > Privacy & Security.

## Build and install

You need macOS 26 or later and Xcode 26 or later.

1. Run `scripts/bundle.sh`. It builds `build/Meetlog.app`.
2. Copy `build/Meetlog.app` to `/Applications` and open it.

The script signs the app ad hoc, so macOS asks for the permissions again after each build. To keep them,
set `MEETLOG_CERTIFICATE` to the name of a code signing certificate in your keychain before you run it.
