# Design review findings — AroundU

**1. Show what's new after an update**

after an update, users open the app and nothing tells them what's new. The bug you fixed and the feature they asked for go unnoticed. Show them as a list on first open after an update, and the user who reported that bug or asked for that feature knows you listened.

**Link:** https://flutterpro.design/details/md/in-app-changelog

**2. Don't let the system navigation bar cover the bottom of scrollable lists**

the last item of scrollable lists gets obscured by the system navigation bar. Leave space as tall as that bar at the end of the list so the last item has a breathing room against the bar.

**Link:** https://flutterpro.design/details/md/safe-area-replacement

**3. Make horizontal lists feel scrollable**

a horizontal scrollable list might not always signal that it's scrollable. Especially when the visible content just fits the view and no item is cut in half. Fading the edge hints users that there's more and they can scroll it.

**Link:** https://flutterpro.design/details/md/shader-mask

**4. Match text selection to your app's colors**

`MaterialApp` applies default tinted colors for text selection in inputs. Match them to your brand colors instead.

**Link:** https://flutterpro.design/details/md/selection-color

**5. Preload images and icons so they don't pop in**

Flutter loads images and icons into memory when a widget first asks for them, and decoding takes time. So they are painted a few frames late. Precache them during splash view so they are ready when painted.

**Link:** https://flutterpro.design/details/md/precache-icons

**6. Teach users swiping an item right and left for actions**

users who don't have muscle memory to look for actions behind items by swiping left and right, never find out those actions exist. Programmatically open and close those actions for the first time user opens that page to teach them the gesture.

**Link:** https://flutterpro.design/details/md/flutter-slidable-controller

**7. Never show "null" on screen**

when a string field comes back `null` or empty from the API and gets displayed directly, the user sees the word "null" or a blank spot on screen. A bad experience, and something they should never see. Instead, gate those values to show "-" or "N/A".

**Link:** https://flutterpro.design/details/md/never-show-null

**8. Format numbers for user's locale**

a raw `1234567` is hard to read. Users expect numbers the way their region writes them: `1,234,567` in the US, `1.234.567` in Germany. Every count, price and big number should be displayed that way.

**Link:** https://flutterpro.design/details/md/format-numbers-for-humans

**9. Add haptic feedback to key moments**

the app feels flat when taps and results happen in silence. A subtle haptic vibration on a tab switch, a successful submit or an error makes the app feel responsive in the hand.

**Link:** https://flutterpro.design/details/md/haptic-feedback

**10. Give Flutter web links a preview card**

shared in WhatsApp, Slack or X, the app's link shows as a bare URL. It should show a proper preview card with a title, description and image.

**Link:** https://flutterpro.design/details/md/flutter-web-og-image

**11. Dismiss the keyboard when the user scrolls**

the user finishes typing and scrolls to see the rest, but the keyboard stays covering half the screen. Scrolling means they're done with the field, so close it for them.

**Link:** https://flutterpro.design/details/md/dismiss-keyboard-on-scroll

**12. Scroll to top when the current bottom nav item is tapped again**

tapping the bottom nav bar item you're already on should scroll that page to the top. It's muscle memory for native app users, so they'll expect it from your apps too.

**Link:** https://flutterpro.design/details/md/bottom-nav-reselect

**13. Show the app version in settings**

when a user reports a bug, the first question is which version they're on, and the app has no place to answer it.

**Link:** https://flutterpro.design/details/md/show-app-version

**14. Don't use mobile page transitions on web and desktop**

web and desktop are click and open. Mobile slide and zoom transitions between pages look cheap there, so pages should switch with no transition.

**Link:** https://flutterpro.design/details/md/web-page-transitions

**15. Scroll the tapped tab fully into view**

in a tab bar, when the user taps a tab that's only half visible, it should scroll fully into view.

**Link:** https://flutterpro.design/details/md/tab-visibility

**16. Show scrollbars on vertical scrollables**

a scrollbar shows the user where they are in the list and how much is left.

**Link:** https://flutterpro.design/details/md/scrollbars

**17. Make the whole GestureDetector area tappable**

by default `GestureDetector` only takes taps on what its child paints, so the padding and the gaps between an icon and a text do nothing. The user taps the row and misses. The whole box should take the tap.

**Link:** https://flutterpro.design/details/md/gesture-detector-hit-area

**18. Keep statusbar tap scrolling to top on iOS**

tapping the statusbar scrolls the page to the top; it's native to iOS and users expect it. It works out of the box, but a custom `ScrollController` silently breaks it.

**Link:** https://flutterpro.design/details/md/statusbar-tap-scroll

**19. Limit text scaling so layouts don't break**

some users increase their device's text size for accessibility, and at high scales layouts overflow and break. After the fix, run the app at the capped scale yourself to confirm nothing breaks.

**Link:** https://flutterpro.design/details/md/text-scale-factor

**20. Update the browser tab title per page**

the tab title shows in the browser tab, history and bookmarks, and when it's the same on every page, a user with several tabs open can't tell them apart. Each page should say what it is.

**Link:** https://flutterpro.design/details/md/browser-tab-title

**21. Unfocus the text field before opening a modal**

opening a modal while a text field is focused brings the keyboard back when the modal closes, even though the user was done typing. Unfocus before opening and it stays away.

**Link:** https://flutterpro.design/details/md/unfocus-before-modal

**22. Show a friendly view when a widget breaks**

when a widget fails to build, users see an empty grey box in release. Show a friendly "Something went wrong" in the app's own colors instead.

**Link:** https://flutterpro.design/details/md/friendly-error-view

**23. Give every text field the right keyboard action**

users should be able to fill a form and submit it with the keyboard's action key alone: it moves them to the next field, and on the last one, submits. No tapping each field by hand.

**Link:** https://flutterpro.design/details/md/text-input-action

**24. Give full-screen modals the modern sheet look**

full-screen modals that open from the bottom either use the iOS 13 sheet style, which looks dated now, or just slide up mechanically. Make them modern and smooth, closing with a pull down from the top.

**Link:** https://flutterpro.design/details/md/adaptive-sheet-route
