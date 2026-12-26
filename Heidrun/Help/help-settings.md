# Settings

Open Settings with **Heidrun → Settings…** (⌘,). Pick a pane in the sidebar; changes apply immediately unless noted.

## General

- **Reopen previous connections on launch** opens the servers you were connected to when you quit, one window each.
- **Remember recent servers** fills File → Recent Servers. Turning it off offers to clear the list.
- **Download folder** is where downloads land. Unfinished files carry the `.heidrunpart` extension; double-click one to resume it.
- **Retry failed downloads** (off by default) resumes a dropped file up to three times, five seconds apart. Folder downloads aren't retried, and neither are downloads the server refuses.
- **Warn before closing a connected window or quitting** asks before you lose a connection. An unanswered quit prompt quits by itself after the time you choose, and you can skip it when logging out, restarting or shutting down.

## Identity

Nickname, icon and emoji are used wherever a bookmark doesn't set its own. A new icon or emoji is sent to servers you're connected to right away. The banner is only visible to you.

## Appearance

**Content density** sets the text size and row spacing of lists, chat and news. **System Setting** follows the macOS sidebar icon size. **Body size** fine-tunes the chosen density.

## Chat & News

- **Timestamps**, **join / leave notifications** and **recently sent messages** (press ↑ in the chat input) can be turned on or off.
- **Download board and threaded news automatically** fetches both when you first open News.
- **Default news view** picks what News opens with. Automatic opens threaded news, or the board when threaded news is empty.

## Notifications

Choose which events post a macOS notification. macOS asks for permission the first time; if you declined, the pane links to System Settings. **Attention** covers the Dock icon, sidebar badges and the window title.

## Sounds

Turn all sounds off, or individual ones. **Play** previews a sound.

## Privacy

- **Refuse private messages** drops private messages from everyone except people you've written to since connecting. **Reply automatically** answers each refused person once with your text.
- **Refuse private chat invitations** drops invitations from everyone.
- **Blocked people** lists the nicknames you've blocked, per server. To block someone, right-click them in the user list or in Messages and choose **Block**. Their messages and invitations are dropped without telling them, also after they reconnect under the same nickname. Common nicknames such as "guest" are only blocked until that person disconnects.

Broadcasts always arrive.

## Connection

- **Default port** is used for new connections. Hotline servers normally listen on 5500.
- **Send keep-alive pings** contacts the server every 30 seconds so it doesn't drop an idle connection. Applies to new connections.
- **Auto-reconnect** tries again after an unexpected disconnect, as often and as far apart as you set. Kicks and failed logins aren't retried. A bookmark can override this.
- **Require Touch ID for saved passwords** asks once per server each time Heidrun runs.

## Developer

**Enable protocol console** adds Window → Protocol Console, which lists every Hotline transaction. It applies to new connections.
