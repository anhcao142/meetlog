# Meetlog

Meetlog is a small macOS menu bar app that turns a meeting into a text file, on your Mac only.

It starts recording by itself when a meeting app uses the microphone, or when you join a call with the
microphone off, and stops when the meeting ends. Then it writes the transcript. Each line has a time and a label: "Me" for your microphone,
"Others" for everyone else in the meeting.

Please check that recording is allowed where you are, and by your employer, before you use Meetlog.

## Which apps start a recording

Microsoft Teams, Zoom, Slack, Chrome, Arc and Firefox. A browser starts a recording for any site that
uses the microphone or holds a live call connection while it plays sound, not only for meetings.

In Zoom and Firefox, a call that you join with the microphone off is recorded only once you turn the
microphone on.

In a browser, "Others" is the sound of every tab, not only the meeting.

Meetlog records one app at a time.

A few seconds after a recording starts, a notification tells you that Meetlog is taking notes. It shows the
name of the meeting.

To end a recording early, choose **Stop Recording** in the menu. The same call is not recorded again.

If you mute yourself in Google Meet in Chrome or in Microsoft Teams, what you say is not recorded, except for
up to about half a second after you press the button. This works when the app is in English and needs the
optional permission under Permissions. In other apps, what you say while muted may still be recorded as "Me",
because some apps keep the microphone open.

If another Chrome tab plays sound while you are muted in Google Meet, such as a video, the transcript has a
note in place of that sound. What people in the meeting say at that moment is left out too, unless the Meet
window is visible and shows that somebody speaks. A video in another browser, such as Safari, is never
recorded.

## The transcript

- Transcripts are saved in the `Meetlog` folder in your home folder. **Open Transcripts Folder** in the
  menu opens it.
- A transcript is named after the meeting in your Mac calendar. Without a matching event, it has the name
  of the app. A Slack call with one other person has the name of that person when Meetlog knows it, unless the
  event has other people or a Slack link.
- If you work for several companies, each one can have its own folder. See Companies below.
- English is the only language.
- In a Google Meet call in Chrome, a line has the name of the person who spoke instead of "Others", if you
  allow it under Permissions. The lines say "Others" when Meetlog is not sure. In a call with several other
  people, or when somebody shares a screen, that includes the time when the Meet tab is hidden behind another
  tab or its window is covered.
- In a Slack call with one other person, the lines of that person have their name too, if you allow it under
  Permissions. This works only when the direct message with that person was open in Slack at some time during the
  call, and the lines before that moment say "Others". If a third person joins such a call, their lines have the
  same name.
- The text is written after the meeting. To read it during the meeting, choose **Show Live Transcript**.
- If you quit Meetlog during a meeting, it writes the transcript the next time it opens.
- Headphones give cleaner "Me" lines. With speakers, the microphone also hears the other people.
  Meetlog leaves out a "Me" line that repeats what the others said at the same time, so a short "Okay" of yours
  can be missing when someone else says it too.

### Companies

To get one folder per company, create the file `companies.json` in the `Meetlog` folder:

```json
{
  "companies": [
    { "folder": "Acme", "emailDomains": ["acme.com", "acme.io"], "slackWorkspaces": ["Acme Team"] },
    { "folder": "Example", "emailDomains": ["example.com"], "apps": ["Microsoft Teams"] }
  ]
}
```

In a Slack call, the workspace decides first, if a company lists it. Then comes the calendar event of the
meeting, by the email domain of its calendar account, then of your address in the invitation, then of its
organizer. The app comes next, but it comes before an event with no meeting link and no other people, such as
focus time. A transcript that fits no company goes to the `Unsorted` folder.

`emailDomains`, `apps` and `slackWorkspaces` are optional. `apps` accepts `Microsoft Teams`, `Zoom`, `Slack`,
`Google Chrome`, `Arc` and `Firefox`. `slackWorkspaces` takes the names of workspaces as the title of the Slack
window shows them, and needs the optional permission under Permissions.

Without the file, transcripts go straight into the `Meetlog` folder. Meetlog reads the file for every new
transcript, never changes it, and does not move older transcripts.

### Search

Choose **Search Transcripts…** in the menu to find a past meeting and read it. The search looks at the titles,
the names of the speakers and everything that was said, in all companies or in one. The best matches come first,
and among similar ones the newest.

- Other forms of a word are found too: "deploy" also finds "deployed".
- Put words in quotes to find them next to each other: `"budget review"`.
- When no transcript has all the words, you see those that have some of them.

For a fast search, Meetlog keeps an index with a copy of the text in `Library/Application Support/Meetlog`, on your
Mac only. A transcript you delete leaves the index the next time you open the search. You can also delete the file
`search.sqlite` there at any time, and Meetlog builds it again.

## Privacy

Meetlog sends nothing anywhere. The audio stays on your Mac and is deleted after the text is saved.
macOS downloads Apple's speech model once, and the transcription then runs on your Mac.

Meetlog only listens. It does not mute your call or change your sound settings.

## Permissions

macOS asks for three permissions:

1. **Microphone**, when Meetlog opens for the first time.
2. **Calendar**, right after the microphone. Meetlog uses it only to name the transcripts, to
   find their company and to show the name of a meeting in a notification, and never changes your calendar. If
   you refuse, transcripts have the name of the app, and only the app or the Slack workspace can tell the
   company.
3. **System audio recording**, when the first meeting starts. Meetlog uses it only for the sound of the
   meeting app.

You can change them in System Settings > Privacy & Security.

Right after the calendar, macOS also asks if Meetlog may send notifications. This is optional. Meetlog tells
you when it starts to record and when something is wrong. macOS hides the banners in a Focus mode. System
Settings > Notifications also has a setting to hide them while you mirror or share the display.

One more permission is optional, and Meetlog never asks for it. In Google Meet calls in Chrome, it is for the
names, to find the calendar event by the link of the call, to stop recording you while you are muted, and to
leave out the sound of other tabs. In Microsoft Teams, it is only to stop recording you while you are muted.
In Slack, it is only to find the workspace of a call and the name of the other person.

In System Settings > Privacy & Security > System & App Protection Override, add Meetlog with the + button.
Choosing only Google Chrome, Microsoft Teams and Slack is enough. Without Slack, `slackWorkspaces` has no effect,
and nobody in a Slack call has a name.
In Chrome, Meetlog reads only Meet pages and the names of the tabs. In Teams, it looks only for the microphone
button. In Slack, it reads only the titles of the windows.

## Build and install

You need macOS 26 or later and Xcode 26 or later.

1. Run `scripts/bundle.sh`. It builds `build/Meetlog.app`.
2. Copy `build/Meetlog.app` to `/Applications` and open it.
3. To open Meetlog by itself when you log in, choose **Start at Login** in the menu.

The script signs the app ad hoc, so macOS asks for the permissions again after each build. To keep them,
set `MEETLOG_CERTIFICATE` to the name of a code signing certificate in your keychain before you run it.
