Opt-in Windows native/browser integration test

Requirements: Windows interactive desktop, .NET Framework C# compiler, Chrome in its standard Program Files location, Node.js 20+, the project's Flutter SDK.
Compile app/windows/assist/AttendedHost.cs together with YanYiText.cs (target winexe, System.Drawing.dll and System.Windows.Forms.dll).
Set YANYI_TEST_HOST to that executable, or to the exact helper extracted from the package being verified.
Set YANYI_TEST_FRAGMENT=1 to split server messages into 4096-byte fragments with 3 ms delay and client messages into 3-byte fragments.
From app/, run: flutter test test/assist_rfb_native_test.dart --concurrency=1

The test creates a visible, harmless input target and a fresh headless Chrome profile. It captures this Windows desktop locally and injects clicks only into that target. It checks native key-down/up from a saved GKME macro, fit/zoom clicks in four rotations, right click, tablet scrolling, virtual keyboard and modifier release, local mouse pan and Ctrl+wheel zoom, real multi-touch pinch/pan followed by a normal tap, noVNC frame decoding, four-quadrant JPEG colors, reconnect, and phone portrait/landscape tools. Native input acknowledgement p95 must be under 500 ms.
It checks right-edge landscape and bottom-edge portrait toolbars, restoring the toolbar from immersive view, live connection information, and native hit testing after zoom. It also exercises GKME split panes, FPS handle placement, shortcut modifier release, and returning from the keyboard and tools in blind mobile sessions. Tool clicks use actual pointer events on visible controls.
It does not test a physical Android phone, WAN reachability, a live user's account or another person's device.
Screenshots and browser profiles stay in the test's system temporary directory; do not publish them.
