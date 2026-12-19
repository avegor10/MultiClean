using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;

namespace MultiClean
{
    public class DriveItem
    {
        public string Path { get; set; }
        public string Display { get; set; }
        public override string ToString() { return Display ?? ""; }
    }

    public class DiskEntry
    {
        public string Name { get; set; }
        public string FullPath { get; set; }
        public long Size { get; set; }
        public bool IsDirectory { get; set; }
        public double Percent { get; set; }
        public override string ToString()
        {
            return (Name ?? "") + " — " + SystemHealth.FormatBytes(Size);
        }
    }

    public class DiskScanResult
    {
        public string RootPath { get; set; }
        public List<DiskEntry> Folders { get; set; }
        public List<DiskEntry> Files { get; set; }
        public long TotalSize { get; set; }
        public int FilesScanned { get; set; }
        public int DirsScanned { get; set; }
        public int Errors { get; set; }
        public bool Cancelled { get; set; }

        public DiskScanResult()
        {
            RootPath = "";
            Folders = new List<DiskEntry>();
            Files = new List<DiskEntry>();
        }
    }

    public static class DiskAnalyzer
    {
        private static bool IsAccessDenied(Exception ex)
        {
            try
            {
                if (ex is UnauthorizedAccessException) return true;
                int hr = ex.HResult;
                return hr == -2147024891 || hr == 5;
            }
            catch { return false; }
        }

        public static DiskScanResult ScanFolder(string path, CancellationToken token, Action<long, string> progress)
        {
            DiskScanResult result = new DiskScanResult();
            if (string.IsNullOrWhiteSpace(path) || !Directory.Exists(path)) return result;
            result.RootPath = path;
            long filesScanned = 0;
            int errors = 0;
            int dirsScanned = 0;
            long total = 0;
            List<DiskEntry> directFiles = new List<DiskEntry>();
            Stopwatch sw = Stopwatch.StartNew();
            long lastReport = 0;
            DirectoryInfo root;
            try { root = new DirectoryInfo(path); }
            catch { result.Errors = 1; return result; }

            IEnumerator<FileSystemInfo> en = null;
            try { en = root.EnumerateFileSystemInfos().GetEnumerator(); }
            catch (Exception ex) { if (IsAccessDenied(ex)) errors++; }

            if (en != null)
            {
                try
                {
                    while (true)
                    {
                        if (token.IsCancellationRequested) { result.Cancelled = true; break; }
                        FileSystemInfo child = null;
                        bool moved = false;
                        try
                        {
                            moved = en.MoveNext();
                            if (moved) child = en.Current;
                        }
                        catch (Exception ex)
                        {
                            if (IsAccessDenied(ex)) errors++;
                            continue;
                        }
                        if (!moved) break;
                        try
                        {
                            FileAttributes attr = child.Attributes;
                            if ((attr & FileAttributes.ReparsePoint) != 0) continue;
                            if ((attr & FileAttributes.Directory) != 0)
                            {
                                DirectoryInfo di = child as DirectoryInfo ?? new DirectoryInfo(child.FullName);
                                long subSize = GetDirectorySize(di.FullName, token, ref filesScanned, ref errors, ref dirsScanned, progress);
                                if (token.IsCancellationRequested) { result.Cancelled = true; break; }
                                result.Folders.Add(new DiskEntry
                                {
                                    Name = di.Name,
                                    FullPath = di.FullName,
                                    Size = subSize,
                                    IsDirectory = true
                                });
                                total += subSize;
                            }
                            else
                            {
                                FileInfo fi = child as FileInfo ?? new FileInfo(child.FullName);
                                long len = fi.Length;
                                filesScanned++;
                                total += len;
                                directFiles.Add(new DiskEntry
                                {
                                    Name = fi.Name,
                                    FullPath = fi.FullName,
                                    Size = len,
                                    IsDirectory = false
                                });
                            }
                        }
                        catch (Exception ex)
                        {
                            if (IsAccessDenied(ex)) errors++;
                        }
                        if (progress != null && sw.ElapsedMilliseconds - lastReport >= 250)
                        {
                            lastReport = sw.ElapsedMilliseconds;
                            try { progress(filesScanned, child != null ? child.FullName : path); } catch { }
                        }
                    }
                }
                finally
                {
                    try { en.Dispose(); } catch { }
                }
            }

            result.FilesScanned = (int)Math.Min(int.MaxValue, filesScanned);
            result.DirsScanned = dirsScanned;
            result.Errors = errors;
            result.TotalSize = total;
            if (!result.Cancelled)
            {
                result.Folders = result.Folders.OrderByDescending(x => x.Size).ThenBy(x => x.Name, StringComparer.OrdinalIgnoreCase).ToList();
                foreach (DiskEntry f in result.Folders)
                {
                    if (total > 0) f.Percent = (double)f.Size / (double)total * 100.0;
                }
                result.Files = directFiles.OrderByDescending(x => x.Size).Take(50).ToList();
                foreach (DiskEntry f in result.Files)
                {
                    if (total > 0) f.Percent = (double)f.Size / (double)total * 100.0;
                }
            }
            return result;
        }

        private static long GetDirectorySize(string path, CancellationToken token, ref long filesScanned, ref int errors, ref int dirsScanned, Action<long, string> progress)
        {
            long total = 0;
            Stack<string> stack = new Stack<string>();
            stack.Push(path);
            Stopwatch sw = Stopwatch.StartNew();
            long lastReport = 0;
            while (stack.Count > 0)
            {
                if (token.IsCancellationRequested) return total;
                string dir = stack.Pop();
                dirsScanned++;
                string[] files = null;
                try { files = Directory.GetFiles(dir); }
                catch (Exception ex)
                {
                    if (IsAccessDenied(ex)) errors++;
                    files = null;
                }
                if (files != null)
                {
                    foreach (string file in files)
                    {
                        if (token.IsCancellationRequested) return total;
                        try
                        {
                            FileInfo fi = new FileInfo(file);
                            if ((fi.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            total += fi.Length;
                            filesScanned++;
                        }
                        catch (Exception ex)
                        {
                            if (IsAccessDenied(ex)) errors++;
                        }
                        if (progress != null && sw.ElapsedMilliseconds - lastReport >= 250)
                        {
                            lastReport = sw.ElapsedMilliseconds;
                            try { progress(filesScanned, dir); } catch { }
                        }
                    }
                }
                string[] subs = null;
                try { subs = Directory.GetDirectories(dir); }
                catch (Exception ex)
                {
                    if (IsAccessDenied(ex)) errors++;
                    subs = null;
                }
                if (subs != null)
                {
                    foreach (string sub in subs)
                    {
                        if (token.IsCancellationRequested) return total;
                        try
                        {
                            DirectoryInfo di = new DirectoryInfo(sub);
                            if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            stack.Push(sub);
                        }
                        catch (Exception ex)
                        {
                            if (IsAccessDenied(ex)) errors++;
                        }
                    }
                }
            }
            return total;
        }
    }
}
