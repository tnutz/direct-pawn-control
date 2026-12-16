# Records what the PC is playing (WASAPI loopback of the default output) for -Secs seconds to raw float32 -Out, and
# prints "rate channels frames glitches". glitches = gaps Windows itself reported (data discontinuity flag).
param([double]$Secs = 10, [string]$Out)
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Runtime.InteropServices; using System.Threading;
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDE {}
[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDE { int EnumAudioEndpoints(int f, int s, out IntPtr c); int GetDefaultAudioEndpoint(int f, int r, out IMMD d); }
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMD { int Activate(ref Guid id, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
[ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAC { int Initialize(int mode, int flags, long dur, long per, IntPtr fmt, IntPtr g); int GetBufferSize(out int n);
  int GetStreamLatency(out long l); int GetCurrentPadding(out int n); int IsFormatSupported(int m, IntPtr f, out IntPtr c);
  int GetMixFormat(out IntPtr f); int GetDevicePeriod(out long a, out long b); int Start(); int Stop(); int Reset();
  int SetEventHandle(IntPtr h); int GetService(ref Guid id, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
[ComImport, Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ICC { int GetBuffer(out IntPtr d, out int n, out int flags, out long dp, out long qp); int ReleaseBuffer(int n); int GetNextPacketSize(out int n); }
public static class Loop { public static string Rec(double secs, string path) {
  IMMD d; Marshal.ThrowExceptionForHR(((IMMDE)(object)new MMDE()).GetDefaultAudioEndpoint(0, 1, out d));
  Guid g = typeof(IAC).GUID; object o; Marshal.ThrowExceptionForHR(d.Activate(ref g, 23, IntPtr.Zero, out o)); IAC ac = (IAC)o;
  IntPtr f; ac.GetMixFormat(out f); int ch = Marshal.ReadInt16(f, 2), rate = Marshal.ReadInt32(f, 4), bits = Marshal.ReadInt16(f, 14);
  if (bits != 32) throw new Exception("mix format is " + bits + " bits");
  Marshal.ThrowExceptionForHR(ac.Initialize(0, 0x20000, 10000000, 0, f, IntPtr.Zero));
  g = typeof(ICC).GUID; Marshal.ThrowExceptionForHR(ac.GetService(ref g, out o)); ICC cc = (ICC)o; ac.Start();
  long total = 0; int gl = 0; bool first = true; DateTime end = DateTime.UtcNow.AddSeconds(secs);
  using (var fs = File.Create(path)) while (DateTime.UtcNow < end) { int n; cc.GetNextPacketSize(out n);
    while (n > 0) { IntPtr p; int fr, fl; long a, b; cc.GetBuffer(out p, out fr, out fl, out a, out b);
      byte[] buf = new byte[fr * ch * 4]; if ((fl & 2) == 0) Marshal.Copy(p, buf, 0, buf.Length);
      if ((fl & 1) != 0 && !first) gl++; first = false;
      fs.Write(buf, 0, buf.Length); total += fr; cc.ReleaseBuffer(fr); cc.GetNextPacketSize(out n); }
    Thread.Sleep(5); }
  ac.Stop(); return rate + " " + ch + " " + total + " " + gl; } }
'@
[Loop]::Rec($Secs, $Out)
