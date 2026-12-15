# Duel privacy policy

_Last updated: 15 December 2026_

Duel is an app for playing card games against other people online or
against a bot. To run online games it keeps a small amount of data about
you. It does not sell your data, show ads, or use advertising or analytics
trackers.

**Games against the bot** run on your phone. Your profile (name and
face), your game record and your settings are saved on your phone (and,
on Android, in the phone's own backup to your Google account if that's
on).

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
- a **restore key** (only a scrambled fingerprint of it on the server) and
  a random **install ID** for this copy of the app. The key also sits in
  the app's settings, which Android's own backup (to your Google account)
  may keep, so a reinstall gets you back as the same player;

**The browser version** (duel.darkroomcamera.app) works the same way:
it signs in anonymously and keeps the same anonymous player in the
browser's own storage (clearing the site's data, or a private window,
makes a new player). It gets no notifications.

Duel has no accounts and never asks for an email address or a sign-in:
moving to a new phone uses a short code from Settings instead.

**Your parties and games.** For online play we keep your party (its code
and who's in it) and the matches you play: who played, the moves, the
result, and when. This is needed to run the game between
two phones, settle results and show your match history and stats. Your
opponent sees your username and your moves in games you play together.

**Notifications.** If you allow notifications (invites, "X added you as
a friend", "your game is starting", "it's your turn" while you're away),
your phone gives us a notification token so we can send them through
Google's Firebase Cloud Messaging (and, on iPhone, Apple's push service).
The message says who and which game; it goes nowhere else. You can turn
them off in your phone's settings; a token that stops working is deleted.

**Moving to a new phone.** Settings > Move to a new phone uploads a copy
of your profile, record, settings and the things you own, kept for at
most 10 minutes behind a one-time code you type into your new phone, then
deleted. Your old phone then starts afresh as a new player.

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
