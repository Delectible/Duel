# Duel privacy policy

_Last updated: 21 December 2026_

Duel is an app for playing card games against other people online or
against a bot. To run online games it keeps a small amount of data about
you. It does not sell your data, show ads, or use advertising or analytics
trackers.

**Games against the bot** run on your phone. Your profile (name and
face), your game record and your settings are saved on your phone (and,
on Android, in the phone's own backup to your Google account if that's
on), and a copy of your account is kept on our server (see "Your account
on all your devices" below).

**Your account.** Duel signs you in anonymously when it starts (no email,
no password), so your pips can be kept online and you can play with
friends. We keep:

- an **account ID** (random, made by the sign-in service), so the server
  knows which phone is which;
- your **pips balance** (the game's play money, which can't be bought or
  cashed out) and how it changed: what you won or lost against bots, and
  the stakes and pots of online games;
- the **name and face** you chose in your profile, shown to the people in
  your party, and to anyone looking at a cash table while you sit at it
  (cash tables are shared by everyone with the app);
- your **app version, platform** (Android / iOS / web), whether the app is
  **open**, **when it was last open** and **what you're doing in it**
  (home, a party, which game), so friends can see you're around and
  notifications only go out when you're away;
- a **friend code** and your **friends list** (their account IDs, names
  and faces). Friends see your name, face, whether you're online and
  which game you're in; nobody else does;
- your **devices**: for each phone, tablet or browser playing as you, a
  random **install ID**, a short name ("Android phone", "iPad",
  "Browser"), its platform, when it was added and last open, and its
  notification token (see below);
- a **restore key** per device (only a scrambled fingerprint of it on the
  server). The key also sits in the app's settings, which Android's own
  backup (to your Google account) may keep, so a reinstall gets you back
  as the same player;

**The browser version** (duel.darkroomcamera.app) works the same way:
it signs in anonymously and keeps the same anonymous player in the
browser's own storage (clearing the site's data, or a private window,
makes a new player). It gets notifications only if you turn them on in
its Settings (the browser asks you).

Duel has no accounts and never asks for an email address or a sign-in:
linking another device uses a short code from Settings instead.

**Your parties and games.** For online play we keep your party (its code
and who's in it) and the matches you play: who played, the moves, the
result, and when. This is needed to run the game between
two phones, settle results and show your match history and stats. Your
opponent sees your username and your moves in games you play together.

**Names, reports and moderators.** The name you choose is checked by the
server against a list of offensive words; a name that doesn't pass shows
to other players as "Player" and a number (you still see your own). You
can **report** another player you're in a party, a game or at a table
with. A report holds: who reported whom (the two account IDs and the
names showing at the time), the reason you picked from three (offensive
name, cheating or stalling, something else), where you were together,
and when. There is nothing to type, and the other player isn't told who
reported them. Reports are deleted after 30 days. Duel's moderators see
them, and can reset a name, or pause a player's games with other people
for a while (the app says so, and for how long). What a moderator does,
with their reason and any note they keep about a player, is logged for
90 days.

**Notifications.** If you allow notifications (invites, "X added you as
a friend", "your game is starting", "it's your turn" while you're away),
your phone gives us a notification token so we can send them through
Google's Firebase Cloud Messaging (and, on iPhone, Apple's push service).
In a browser, the token comes from the browser's own push service. The
message says who and which game; it goes nowhere else. Your latest
invite or new friend is also kept for a day, so the app shows it while
it's open even without notifications. You can turn them off in your
phone's or browser's settings; a token that stops working is deleted.

**Your account on all your devices.** So that your phone, a tablet and
a browser can all be you, the server keeps a copy of your account: your
name and face, the things you own, your game record and stats, your
notebook (records, the people you've played and what they did,
achievements, streaks), your settings (theme, card back, music and
sound, volumes, currency, recent stakes) and a Tournament or Boss Tables
game in progress. Only you (your devices) can read it. It's saved a few
seconds after it changes and read when Duel opens. Linking a device uses a
one-time code from Settings > Your devices, kept for at most 10 minutes
and then deleted. Settings > Your devices lists your devices; Remove
takes one off, and it starts afresh as a new player. (Older versions of
the app could move to a new phone with a code instead: that copy of the
account was kept for at most 10 minutes.)

**Where it's kept.** Account and game data is stored on the servers of the
cloud provider that runs Duel's online games, which processes it only on
our behalf. Data is sent over encrypted connections (HTTPS / TLS). We
don't share it with anyone else, except where the law requires it.

**Crash reports.** If the app crashes, details may be kept on your phone
to help fix the problem. They are not sent anywhere unless you choose to
send one to us.

**How long we keep it.** Your account and match history are kept while
your account exists. When you delete your account they are deleted within
30 days. Games you played may still show your opponent that they played
"a deleted player".

<a id="deleting-your-account"></a>
**Deleting your account.** Delete it in the app (Settings > Delete
account, once accounts arrive), or ask us to delete it by opening an
issue at https://github.com/Delectible/Duel/issues with your username
(don't post your email address there). Uninstalling the app removes
everything it stored on your phone; it does not delete your online
account.

**Children.** Duel is not directed at children under 13 and we don't
knowingly collect data from them. If you think a child has made an
account, tell us and we'll delete it.

**Changes.** If what we collect changes, we'll update this page and the
date at the top.

**Contact.** Questions: open an issue at
https://github.com/Delectible/Duel/issues.
