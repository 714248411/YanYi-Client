using System;
using System.Runtime.InteropServices;
using System.Text;

internal static class YanYiText {
    [StructLayout(LayoutKind.Sequential)]
    struct Mouse { public int x, y; public uint data, flags, time; public UIntPtr extra; }
    [StructLayout(LayoutKind.Sequential)]
    struct Keyboard { public ushort key, scan; public uint flags, time; public UIntPtr extra; }
    [StructLayout(LayoutKind.Explicit)]
    struct Payload { [FieldOffset(0)] public Mouse mouse; [FieldOffset(0)] public Keyboard keyboard; }
    [StructLayout(LayoutKind.Sequential)]
    struct Input { public uint type; public Payload value; }
    [DllImport("user32.dll")] static extern uint SendInput(uint count, Input[] input, int size);
    public static bool FromBase64(string data) {
        try { return Type(new UTF8Encoding(false,true).GetString(Convert.FromBase64String(data))); }
        catch (FormatException) { return false; }
        catch (DecoderFallbackException) { return false; }
    }
    public static bool Type(string text) {
        if (text.Length == 0 || text.Length > 512 || Array.Exists(text.ToCharArray(), c => c < 32 || c == 127)) return false;
        var events = new Input[text.Length * 2];
        for (int i=0; i<events.Length; i++) {
            events[i].type=1;
            events[i].value.keyboard.scan=text[i/2];
            events[i].value.keyboard.flags=4u | ((i%2==1) ? 2u : 0u);
        }
        return SendInput((uint)events.Length, events, Marshal.SizeOf(typeof(Input))) == events.Length;
    }
}
