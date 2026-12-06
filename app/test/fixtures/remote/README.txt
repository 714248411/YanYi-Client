Opt-in Windows native/browser integration test

Requirements: Windows interactive desktop, .NET Framework C# compiler, Chrome in its standard Program Files location, Node.js 20+, the project's Flutter SDK.
Compile app/windows/assist/AttendedHost.cs (target winexe, System.Drawing.dll and System.Windows.Forms.dll).
Set YANYI_TEST_HOST to that executable, or to the exact helper extracted from the package being verified.
Set YANYI_TEST_FRAGMENT=1 to split server messages into 4096-byte fragments with 3 ms delay and client messages into 3-byte fragments.
From app/, run: flutter test test/assist_rfb_native_test.dart --concurrency=1

The test creates a visible, harmless input target and a fresh headless Chrome profile. It captures this Windows desktop locally and injects clicks only into that target. It checks native key-down/up from a saved GKME macro, four rotation coordinate transforms, noVNC frame decoding, four-quadrant JPEG colors, reconnect, and the mobile-size drawer. Native input acknowledgement p95 must be under 500 ms.
It does not test a physical Android phone, WAN reachability, a live user's account or another person's device.
Screenshots and browser profiles stay in the test's system temporary directory; do not publish them.
