using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

namespace MultiClean
{
    public static class Native
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct FILETIME64
        {
            public uint Low;
            public uint High;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MEMORYSTATUSEX
        {
            public uint dwLength;
            public uint dwMemoryLoad;
            public ulong ullTotalPhys;
            public ulong ullAvailPhys;
            public ulong ullTotalPageFile;
            public ulong ullAvailPageFile;
            public ulong ullTotalVirtual;
            public ulong ullAvailVirtual;
            public ulong ullAvailExtendedVirtual;
        }

        private const uint PROCESS_QUERY_INFORMATION = 0x0400;
        private const uint PROCESS_SET_QUOTA = 0x0100;
        public const int ATTACH_PARENT_PROCESS = -1;
        public const uint SHERB_NOCONFIRMATION = 1;
        public const uint SHERB_NOPROGRESSUI = 2;
        public const uint SHERB_NOSOUND = 4;

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetSystemTimes(out FILETIME64 idleTime, out FILETIME64 kernelTime, out FILETIME64 userTime);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

        [DllImport("kernel32.dll")]
        private static extern ulong GetTickCount64();

        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();

        [DllImport("kernel32.dll")]
        public static extern bool AttachConsole(int dwProcessId);

        [DllImport("kernel32.dll")]
        public static extern bool FreeConsole();

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr hObject);

        [DllImport("kernel32.dll", EntryPoint = "K32EmptyWorkingSet")]
        private static extern bool EmptyWorkingSet(IntPtr hProcess);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SHEmptyRecycleBin(IntPtr hwnd, string pszRootPath, uint dwFlags);

        private static bool _cpuStarted = false;
        private static ulong _prevIdle = 0;
        private static ulong _prevTotal = 0;
        private static DateTime _prevCpuAt = DateTime.MinValue;

        private static ulong ToU64(FILETIME64 ft)
        {
            return ((ulong)ft.High << 32) | ft.Low;
        }

        private static bool ReadSystemTimes(out ulong idle, out ulong total)
        {
            idle = 0;
            total = 0;
            FILETIME64 i, k, u;
            if (!GetSystemTimes(out i, out k, out u)) return false;
            idle = ToU64(i);
            total = ToU64(k) + ToU64(u);
            return true;
        }

        public static void InitCpu()
        {
            try
            {
                ulong idle, total;
                if (ReadSystemTimes(out idle, out total))
                {
                    _prevIdle = idle;
                    _prevTotal = total;
                    _prevCpuAt = DateTime.UtcNow;
                    _cpuStarted = true;
                }
            }
            catch { }
        }

        public static double GetCpuLoad()
        {
            try
            {
                ulong idle, total;
                if (!ReadSystemTimes(out idle, out total)) return -1;
                DateTime now = DateTime.UtcNow;
                double elapsed = (now - _prevCpuAt).TotalMilliseconds;
                if (!_cpuStarted || total < _prevTotal || idle < _prevIdle || elapsed > 1000.0 || elapsed < 50.0)
                {
                    _prevIdle = idle;
                    _prevTotal = total;
                    _prevCpuAt = now;
                    _cpuStarted = true;
                    System.Threading.Thread.Sleep(100);
                    if (!ReadSystemTimes(out idle, out total)) return -1;
                }
                if (total <= _prevTotal || idle < _prevIdle)
                {
                    _prevIdle = idle;
                    _prevTotal = total;
                    _prevCpuAt = DateTime.UtcNow;
                    _cpuStarted = true;
                    return -1;
                }
                ulong dIdle = idle - _prevIdle;
                ulong dTotal = total - _prevTotal;
                _prevIdle = idle;
                _prevTotal = total;
                _prevCpuAt = DateTime.UtcNow;
                _cpuStarted = true;
                if (dTotal == 0) return 0;
                double v = (1.0 - ((double)dIdle / (double)dTotal)) * 100.0;
                if (v < 0) v = 0;
                if (v > 100) v = 100;
                return v;
            }
            catch { return -1; }
        }

        public static double[] GetMemoryGB()
        {
            try
            {
                MEMORYSTATUSEX ms = new MEMORYSTATUSEX();
                ms.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (!GlobalMemoryStatusEx(ref ms)) return new double[0];
                return new double[]
                {
                    ms.ullTotalPhys / 1073741824.0,
                    (ms.ullTotalPhys - ms.ullAvailPhys) / 1073741824.0
                };
            }
            catch { return new double[0]; }
        }

        public static long GetUptimeSeconds()
        {
            try { return (long)(GetTickCount64() / 1000UL); }
            catch { return 0; }
        }

        public static long TrimWorkingSets(out int trimmed)
        {
            long freed = 0;
            int count = 0;
            int selfId = -1;
            try { using (Process self = Process.GetCurrentProcess()) { selfId = self.Id; } }
            catch { }
            Process[] procs;
            try { procs = Process.GetProcesses(); }
            catch { procs = new Process[0]; }
            try
            {
                for (int i = 0; i < procs.Length; i++)
                {
                    Process p = procs[i];
                    IntPtr h = IntPtr.Zero;
                    try
                    {
                        if (p.Id <= 4 || p.Id == selfId) continue;
                        long before = p.WorkingSet64;
                        if (before < 8388608L) continue;
                        h = OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_SET_QUOTA, false, p.Id);
                        if (h == IntPtr.Zero) continue;
                        if (EmptyWorkingSet(h))
                        {
                            p.Refresh();
                            long after = p.WorkingSet64;
                            if (after < before) freed += (before - after);
                            count++;
                        }
                    }
                    catch { }
                    finally { if (h != IntPtr.Zero) CloseHandle(h); }
                }
            }
            finally
            {
                for (int i = 0; i < procs.Length; i++)
                {
                    try { procs[i].Dispose(); } catch { }
                }
            }
            trimmed = count;
            return freed;
        }

        public static int EmptyRecycleBin(IntPtr hwnd, string rootPath)
        {
            try
            {
                return SHEmptyRecycleBin(hwnd, rootPath, SHERB_NOCONFIRMATION | SHERB_NOPROGRESSUI | SHERB_NOSOUND);
            }
            catch { return -1; }
        }
    }
}
