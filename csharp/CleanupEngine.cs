using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace MultiClean
{
    public static class CleanupEngine
    {
        public static readonly bool IsAdmin = CheckAdmin();
        private static string _lastOwnershipError = "";

        public static readonly List<CleanupCategory> Categories = BuildCategories();

        private static bool CheckAdmin()
        {
            try
            {
                using (WindowsIdentity id = WindowsIdentity.GetCurrent())
                {
                    WindowsPrincipal pr = new WindowsPrincipal(id);
                    return pr.IsInRole(WindowsBuiltInRole.Administrator);
                }
            }
            catch { return false; }
        }

        private static string LocalAppData
        {
            get { return Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData); }
        }

        private static string WindowsDir
        {
            get { return Environment.GetFolderPath(Environment.SpecialFolder.Windows); }
        }

        private static string ProgramDataDir
        {
            get { return Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData); }
        }

        private static string UserTempPath
        {
            get
            {
                string t = Environment.GetEnvironmentVariable("TEMP");
                if (string.IsNullOrWhiteSpace(t)) t = Path.Combine(LocalAppData, "Temp");
                return t;
            }
        }

        private static List<CleanupCategory> BuildCategories()
        {
            string local = LocalAppData;
            string win = WindowsDir;
            string pd = ProgramDataDir;
            List<CleanupCategory> defs = new List<CleanupCategory>();
            defs.Add(new CleanupCategory
            {
                Key = "TempUser",
                Title = "Временные файлы пользователя",
                Hint = "Temp старше 12 часов",
                Admin = false,
                Default = true,
                Danger = false,
                Kind = "old",
                Hours = 12,
                Paths = new string[] { UserTempPath }
            });
            defs.Add(new CleanupCategory
            {
                Key = "ShaderCache",
                Title = "Кэш шейдеров DirectX / NVIDIA",
                Hint = "пересоздаётся автоматически",
                Admin = false,
                Default = true,
                Danger = false,
                Kind = "all",
                Paths = new string[]
                {
                    Path.Combine(local, "D3DSCache"),
                    Path.Combine(local, "NVIDIA", "DXCache"),
                    Path.Combine(local, "NVIDIA", "GLCache")
                }
            });
            defs.Add(new CleanupCategory
            {
                Key = "BrowserCaches",
                Title = "Кэш браузеров",
                Hint = "Chrome, Edge, Яндекс Браузер, Brave, Firefox (закройте браузеры)",
                Admin = false,
                Default = false,
                Danger = false,
                Kind = "browsercache",
                Paths = new string[0]
            });
            defs.Add(new CleanupCategory
            {
                Key = "WerReports",
                Title = "Отчёты об ошибках и дампы пользователя",
                Hint = "CrashDumps и WER пользователя",
                Admin = false,
                Default = false,
                Danger = false,
                Kind = "all",
                Paths = new string[]
                {
                    Path.Combine(local, "CrashDumps"),
                    Path.Combine(local, "Microsoft", "Windows", "WER", "ReportQueue"),
                    Path.Combine(local, "Microsoft", "Windows", "WER", "ReportArchive")
                }
            });
            defs.Add(new CleanupCategory
            {
                Key = "WerReportsSystem",
                Title = "Системные отчёты об ошибках Windows",
                Hint = "WER в ProgramData, нужны права администратора",
                Admin = true,
                Default = false,
                Danger = false,
                Kind = "all",
                Paths = new string[]
                {
                    Path.Combine(pd, "Microsoft", "Windows", "WER", "ReportQueue"),
                    Path.Combine(pd, "Microsoft", "Windows", "WER", "ReportArchive")
                }
            });
            defs.Add(new CleanupCategory
            {
                Key = "ThumbCache",
                Title = "Кэш эскизов Проводника",
                Hint = "старше 7 дней; занятые файлы пропускаются",
                Admin = false,
                Default = false,
                Danger = false,
                Kind = "cachefiles",
                Days = 7,
                Paths = new string[] { Path.Combine(local, "Microsoft", "Windows", "Explorer") }
            });
            defs.Add(new CleanupCategory
            {
                Key = "RecycleBin",
                Title = "Корзина",
                Hint = "БЕЗВОЗВРАТНО удаляет всё содержимое корзины",
                Admin = false,
                Default = false,
                Danger = true,
                Kind = "recycle",
                Paths = new string[0]
            });
            defs.Add(new CleanupCategory
            {
                Key = "TempWindows",
                Title = "Temp Windows",
                Hint = "старше 7 дней, нужны права администратора",
                Admin = true,
                Default = false,
                Danger = false,
                Kind = "old",
                Hours = 168,
                Paths = new string[] { Path.Combine(win, "Temp") }
            });
            defs.Add(new CleanupCategory
            {
                Key = "WuCache",
                Title = "Кэш загрузок Windows Update",
                Hint = "нужны права администратора",
                Admin = true,
                Default = false,
                Danger = false,
                Kind = "all",
                Paths = new string[] { Path.Combine(win, "SoftwareDistribution", "Download") }
            });
            defs.Add(new CleanupCategory
            {
                Key = "DeliveryOpt",
                Title = "Кэш Доставки оптимизации",
                Hint = "нужны права администратора",
                Admin = true,
                Default = false,
                Danger = false,
                Kind = "all",
                Paths = new string[] { Path.Combine(win, "ServiceProfiles", "NetworkService", "AppData", "Local", "Microsoft", "Windows", "DeliveryOptimization", "Cache") }
            });
            defs.Add(new CleanupCategory
            {
                Key = "Prefetch",
                Title = "Файлы Prefetch",
                Hint = "старше 7 дней, нужны права администратора",
                Admin = true,
                Default = false,
                Danger = false,
                Kind = "old",
                Hours = 168,
                Paths = new string[] { Path.Combine(win, "Prefetch") }
            });
            defs.Add(new CleanupCategory
            {
                Key = "Minidump",
                Title = "Мини-дампы ошибок",
                Hint = "C:\\Windows\\Minidump, нужны права администратора",
                Admin = true,
                Default = false,
                Danger = false,
                Kind = "all",
                Paths = new string[] { Path.Combine(win, "Minidump") }
            });
            return defs;
        }

        private static DateTime ToUtc(DateTime value)
        {
            if (value.Kind == DateTimeKind.Utc) return value;
            return value.ToUniversalTime();
        }

        public static bool TestPathIsReparse(string path)
        {
            if (string.IsNullOrWhiteSpace(path)) return false;
            try
            {
                FileAttributes attr = File.GetAttributes(path);
                return (attr & FileAttributes.ReparsePoint) != 0;
            }
            catch { return false; }
        }

        private static bool IsAccessDeniedException(Exception ex)
        {
            Exception probe = ex;
            for (int i = 0; i < 8 && probe != null; i++)
            {
                if (probe is UnauthorizedAccessException) return true;
                try
                {
                    int hr = probe.HResult;
                    if (hr == -2147024891 || hr == 5) return true;
                }
                catch { }
                probe = probe.InnerException;
            }
            return false;
        }

        private static bool IsAccessDeniedMessage(string text)
        {
            if (string.IsNullOrEmpty(text)) return false;
            return Regex.IsMatch(text,
                "отказано в доступе|доступ запрещ[её]н|не разрешена|санкционированн|access to the path is denied|access is denied|access denied|\\bdenied\\b|unauthorized|privilege|привилег|запрещ",
                RegexOptions.IgnoreCase);
        }

        private static bool IsAccessDeniedError(Exception ex, string text)
        {
            if (IsAccessDeniedException(ex)) return true;
            string allMsg = text ?? "";
            Exception probe = ex;
            for (int i = 0; i < 8 && probe != null; i++)
            {
                try { allMsg += " " + (probe.Message ?? ""); } catch { }
                probe = probe.InnerException;
            }
            return IsAccessDeniedMessage(allMsg);
        }

        public static TreeReparseResult FindTreeReparse(string path)
        {
            TreeReparseResult result = new TreeReparseResult();
            if (string.IsNullOrWhiteSpace(path)) { result.Complete = false; return result; }
            DirectoryInfo root;
            try { root = new DirectoryInfo(path); }
            catch { result.Complete = false; return result; }
            try
            {
                if (!root.Exists) return result;
                result.Exists = true;
                if ((root.Attributes & FileAttributes.ReparsePoint) != 0)
                {
                    result.HasReparse = true;
                    result.ReparsePath = root.FullName;
                    return result;
                }
            }
            catch (Exception ex)
            {
                result.Complete = false;
                if (IsAccessDeniedException(ex)) result.AccessDenied = true;
                try { result.InaccessiblePath = root.FullName; } catch { }
                return result;
            }
            Stack<DirectoryInfo> stack = new Stack<DirectoryInfo>();
            stack.Push(root);
            int files = 0;
            long bytes = 0;
            while (stack.Count > 0)
            {
                DirectoryInfo dir = stack.Pop();
                FileSystemInfo[] entries = null;
                try { entries = dir.GetFileSystemInfos(); }
                catch (Exception ex)
                {
                    result.Complete = false;
                    if (IsAccessDeniedException(ex)) result.AccessDenied = true;
                    if (string.IsNullOrEmpty(result.InaccessiblePath))
                    {
                        try { result.InaccessiblePath = dir.FullName; } catch { }
                    }
                    continue;
                }
                foreach (FileSystemInfo e in entries)
                {
                    try
                    {
                        FileAttributes at = e.Attributes;
                        if ((at & FileAttributes.ReparsePoint) != 0)
                        {
                            result.HasReparse = true;
                            result.ReparsePath = e.FullName;
                            result.Bytes = bytes;
                            result.FileCount = files;
                            return result;
                        }
                        if ((at & FileAttributes.Directory) != 0)
                        {
                            stack.Push((DirectoryInfo)e);
                        }
                        else
                        {
                            files++;
                            try
                            {
                                FileInfo fi = e as FileInfo;
                                if (fi != null) bytes += fi.Length;
                            }
                            catch { }
                        }
                    }
                    catch (Exception ex)
                    {
                        result.Complete = false;
                        if (IsAccessDeniedException(ex)) result.AccessDenied = true;
                        if (string.IsNullOrEmpty(result.InaccessiblePath))
                        {
                            try { result.InaccessiblePath = e.FullName; } catch { }
                        }
                    }
                }
            }
            result.Bytes = bytes;
            result.FileCount = files;
            return result;
        }

        public static bool TestDirectoryListable(string path)
        {
            try
            {
                if (!Directory.Exists(path)) return true;
                IEnumerator<string> en = Directory.EnumerateFileSystemEntries(path).GetEnumerator();
                try { en.MoveNext(); }
                finally { try { en.Dispose(); } catch { } }
                return true;
            }
            catch { return false; }
        }

        public static OldTreeData GetOldTreeData(string path, DateTime cutoffUtc)
        {
            DateTime cut = ToUtc(cutoffUtc);
            OldTreeData data = new OldTreeData();
            if (string.IsNullOrWhiteSpace(path)) return data;
            DirectoryInfo root;
            try { root = new DirectoryInfo(path); }
            catch
            {
                data.AccessDenied = true;
                data.InaccessiblePath = path;
                return data;
            }
            try
            {
                if (!root.Exists) return data;
                if ((root.Attributes & FileAttributes.ReparsePoint) != 0) return data;
            }
            catch
            {
                data.AccessDenied = true;
                data.InaccessiblePath = path;
                return data;
            }
            Stack<DirectoryInfo> stack = new Stack<DirectoryInfo>();
            stack.Push(root);
            while (stack.Count > 0)
            {
                DirectoryInfo dir = stack.Pop();
                FileInfo[] files = null;
                try { files = dir.GetFiles(); }
                catch
                {
                    data.AccessDenied = true;
                    if (string.IsNullOrEmpty(data.InaccessiblePath))
                    {
                        try { data.InaccessiblePath = dir.FullName; } catch { }
                    }
                }
                if (files != null)
                {
                    foreach (FileInfo f in files)
                    {
                        try
                        {
                            if ((f.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            if (f.LastWriteTimeUtc < cut)
                            {
                                data.Files.Add(f);
                                data.Bytes += f.Length;
                                data.Count++;
                            }
                        }
                        catch { }
                    }
                }
                DirectoryInfo[] subs = null;
                try { subs = dir.GetDirectories(); }
                catch
                {
                    data.AccessDenied = true;
                    if (string.IsNullOrEmpty(data.InaccessiblePath))
                    {
                        try { data.InaccessiblePath = dir.FullName; } catch { }
                    }
                }
                if (subs != null)
                {
                    foreach (DirectoryInfo d in subs)
                    {
                        try
                        {
                            if ((d.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            data.Dirs.Add(d);
                            stack.Push(d);
                        }
                        catch { }
                    }
                }
            }
            return data;
        }

        public static RecycleInfo GetRecycleInfo()
        {
            int cnt = 0;
            long bytes = 0;
            try
            {
                Type shellType = Type.GetTypeFromProgID("Shell.Application");
                if (shellType == null) throw new Exception("Оболочка Windows недоступна.");
                dynamic sh = Activator.CreateInstance(shellType);
                dynamic ns = sh.Namespace(10);
                if (ns == null) throw new Exception("Оболочка Windows не вернула содержимое корзины.");
                dynamic items = ns.Items();
                if (items == null) throw new Exception("Не удалось получить список элементов корзины.");
                cnt = (int)items.Count;
                foreach (dynamic it in items)
                {
                    try { bytes += Convert.ToInt64(it.Size); } catch { }
                }
                return new RecycleInfo { Count = cnt, Bytes = bytes };
            }
            catch (Exception ex)
            {
                string err = ex.Message;
                if (string.IsNullOrEmpty(err)) err = "Не удалось получить сведения о корзине.";
                return new RecycleInfo { Count = 0, Bytes = 0, Error = err };
            }
        }

        private static bool PathExists(string path)
        {
            try { return File.Exists(path) || Directory.Exists(path); }
            catch { return false; }
        }

        private static void ClearReadOnlyRecursive(string dir)
        {
            try
            {
                DirectoryInfo di = new DirectoryInfo(dir);
                FileAttributes attr = di.Attributes;
                if ((attr & FileAttributes.ReparsePoint) != 0) return;
                if ((attr & FileAttributes.ReadOnly) != 0)
                {
                    try { di.Attributes = attr & ~FileAttributes.ReadOnly; } catch { }
                }
                foreach (FileInfo f in di.GetFiles())
                {
                    try
                    {
                        FileAttributes fa = f.Attributes;
                        if ((fa & FileAttributes.ReparsePoint) != 0) continue;
                        if ((fa & FileAttributes.ReadOnly) != 0) f.Attributes = fa & ~FileAttributes.ReadOnly;
                    }
                    catch { }
                }
                foreach (DirectoryInfo sub in di.GetDirectories())
                {
                    try
                    {
                        if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) ClearReadOnlyRecursive(sub.FullName);
                    }
                    catch { }
                }
            }
            catch { }
        }

        private static void DeleteDirectoryForce(string path)
        {
            if (!Directory.Exists(path)) return;
            ClearReadOnlyRecursive(path);
            Directory.Delete(path, true);
        }

        public static RemovalResult RemoveItemCounted(FileSystemInfo item)
        {
            RemovalResult result = new RemovalResult();
            if (item == null || string.IsNullOrEmpty(item.FullName))
            {
                result.Message = "Некорректный элемент.";
                return result;
            }
            string path = item.FullName;
            bool isContainer = item is DirectoryInfo;
            FileAttributes? attr = null;
            try { attr = item.Attributes; } catch { }
            if (attr == null)
            {
                try { attr = File.GetAttributes(path); } catch { }
            }
            if (attr == null)
            {
                result.Message = "Не удалось прочитать атрибуты элемента (нет доступа).";
                result.AccessDenied = true;
                return result;
            }
            if ((attr.Value & FileAttributes.Directory) != 0) isContainer = true;
            if ((attr.Value & FileAttributes.ReparsePoint) != 0)
            {
                result.Message = "Пропущено: символическая ссылка или точка подключения.";
                return result;
            }
            long initialSize = 0;
            int initialCount = 0;
            if (isContainer)
            {
                TreeReparseResult tree = FindTreeReparse(path);
                if (tree.HasReparse)
                {
                    result.Message = "Пропущено: внутри папки есть символическая ссылка или точка подключения (" + tree.ReparsePath + ").";
                    return result;
                }
                if (!tree.Complete)
                {
                    result.Message = "Не удалось проверить папку на наличие символических ссылок (нет доступа).";
                    result.AccessDenied = tree.AccessDenied;
                    if (!result.AccessDenied) result.Message = "Не удалось проверить папку на наличие символических ссылок.";
                    return result;
                }
                initialSize = tree.Bytes;
                initialCount = tree.FileCount;
                result.TotalCount = initialCount;
            }
            else
            {
                initialCount = 1;
                result.TotalCount = 1;
                try
                {
                    FileInfo fi = new FileInfo(path);
                    if (fi.Exists) initialSize = fi.Length;
                }
                catch { }
                if ((attr.Value & FileAttributes.ReadOnly) != 0)
                {
                    try
                    {
                        FileAttributes newAttr = attr.Value & ~FileAttributes.ReadOnly;
                        File.SetAttributes(path, newAttr);
                    }
                    catch { }
                }
            }
            try
            {
                if (isContainer) DeleteDirectoryForce(path);
                else File.Delete(path);
                result.Ok = true;
                result.Bytes = initialSize;
                result.Count = initialCount;
                return result;
            }
            catch (Exception ex)
            {
                string msg = ex.Message;
                bool denied = IsAccessDeniedError(ex, msg);
                if (!PathExists(path))
                {
                    result.Ok = true;
                    result.Bytes = initialSize;
                    result.Count = initialCount;
                    return result;
                }
                long remaining = -1;
                if (isContainer)
                {
                    TreeReparseResult afterTree = FindTreeReparse(path);
                    if (afterTree.Complete && !afterTree.HasReparse) remaining = afterTree.Bytes;
                }
                else
                {
                    try
                    {
                        FileInfo fi2 = new FileInfo(path);
                        if (fi2.Exists) remaining = fi2.Length;
                    }
                    catch { }
                }
                long freed = 0;
                if (remaining >= 0)
                {
                    freed = initialSize - remaining;
                    if (freed < 0) freed = 0;
                }
                result.Ok = false;
                result.Bytes = freed;
                result.Message = msg;
                result.AccessDenied = denied;
                return result;
            }
        }

        public static string GetFriendlyCleanError(string rawError)
        {
            if (string.IsNullOrEmpty(rawError)) return "";
            if (IsAccessDeniedMessage(rawError))
                return "Файлы защищены системой или правами доступа. Перезагрузите компьютер и повторите очистку.";
            if (Regex.IsMatch(rawError, "символическая ссылка|точка подключения|reparse|Пропущено:", RegexOptions.IgnoreCase))
                return "Некоторые элементы пропущены: внутри папок найдены символические ссылки или точки подключения — для безопасности они не удаляются.";
            if (Regex.IsMatch(rawError, "используется|used by another process|being used|is being used|cannot access the file|process cannot access|занят|locked|блокирован", RegexOptions.IgnoreCase))
                return "Файлы используются другой программой (например, браузером или антивирусом). Закройте её и повторите очистку.";
            return "Не удалось удалить часть файлов. Перезагрузите компьютер и повторите очистку.";
        }

        private static int RunTool(string exe, string args)
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = exe;
                psi.Arguments = args;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                using (Process p = Process.Start(psi))
                {
                    if (p == null) return -1;
                    try { p.StandardOutput.ReadToEnd(); } catch { }
                    try { p.StandardError.ReadToEnd(); } catch { }
                    p.WaitForExit();
                    return p.ExitCode;
                }
            }
            catch { return -1; }
        }

        private static bool InvokeTakeOwnershipTool(string path, bool recurse, string takeownPath, string icaclsPath, bool hasTakeown, bool hasIcacls)
        {
            bool anyOk = false;
            int? lastCode = null;
            if (hasTakeown)
            {
                string args = "/F \"" + path + "\" /A" + (recurse ? " /R /D Y" : "");
                int code1 = RunTool(takeownPath, args);
                lastCode = code1;
                if (code1 == 0) anyOk = true;
            }
            if (hasIcacls)
            {
                string args = "\"" + path + "\" /grant *S-1-5-32-544:F" + (recurse ? " /T" : "") + " /C /Q";
                int code2 = RunTool(icaclsPath, args);
                lastCode = code2;
                if (code2 == 0) anyOk = true;
            }
            if (!anyOk && lastCode.HasValue)
            {
                _lastOwnershipError = "takeown/icacls завершились с кодом " + lastCode.Value + ".";
            }
            return anyOk;
        }

        public static bool InvokeTakeOwnership(string path)
        {
            _lastOwnershipError = "";
            if (!IsAdmin) { _lastOwnershipError = "Нужны права администратора."; return false; }
            if (string.IsNullOrWhiteSpace(path)) return false;
            if (TestPathIsReparse(path))
            {
                _lastOwnershipError = "Пропущено: путь является символической ссылкой или точкой подключения.";
                return false;
            }
            try
            {
                string windir = WindowsDir;
                string takeown = Path.Combine(windir, "System32", "takeown.exe");
                string icacls = Path.Combine(windir, "System32", "icacls.exe");
                bool hasTakeown = File.Exists(takeown);
                bool hasIcacls = File.Exists(icacls);
                if (!hasTakeown && !hasIcacls)
                {
                    _lastOwnershipError = "Утилиты takeown/icacls не найдены.";
                    return false;
                }
                bool isDir = Directory.Exists(path);
                if (isDir)
                {
                    TreeReparseResult tree = FindTreeReparse(path);
                    int guard = 0;
                    while (!tree.Complete && tree.AccessDenied && !tree.HasReparse && !string.IsNullOrEmpty(tree.InaccessiblePath) && guard < 5)
                    {
                        guard++;
                        string sub = tree.InaccessiblePath;
                        if (string.IsNullOrWhiteSpace(sub)) break;
                        if (TestPathIsReparse(sub))
                        {
                            _lastOwnershipError = "Пропущено: внутри папки есть символическая ссылка или точка подключения.";
                            return false;
                        }
                        InvokeTakeOwnershipTool(sub, false, takeown, icacls, hasTakeown, hasIcacls);
                        TreeReparseResult next = FindTreeReparse(path);
                        if (next.InaccessiblePath == tree.InaccessiblePath && next.Complete == tree.Complete)
                        {
                            tree = next;
                            break;
                        }
                        tree = next;
                    }
                    if (tree.HasReparse)
                    {
                        _lastOwnershipError = "Пропущено: внутри папки обнаружена символическая ссылка или точка подключения (" + tree.ReparsePath + ").";
                        return false;
                    }
                    if (!tree.Complete)
                    {
                        _lastOwnershipError = "Не удалось полностью проверить папку на символические ссылки — смена владельца отменена.";
                        return false;
                    }
                }
                bool ok = InvokeTakeOwnershipTool(path, isDir, takeown, icacls, hasTakeown, hasIcacls);
                if (!ok)
                {
                    if (string.IsNullOrEmpty(_lastOwnershipError)) _lastOwnershipError = "Не удалось изменить владельца или права доступа.";
                    return false;
                }
                return true;
            }
            catch (Exception ex)
            {
                _lastOwnershipError = ex.Message;
                return false;
            }
        }

        public static RemovalResult RemoveProtectedItem(FileSystemInfo item)
        {
            RemovalResult first = RemoveItemCounted(item);
            if (first.Ok) return first;
            if (!first.AccessDenied) return first;
            if (!IsAdmin)
            {
                first.Message = (first.Message + " (нужны права администратора)").Trim();
                return first;
            }
            try { Application.DoEvents(); } catch { }
            _lastOwnershipError = "";
            bool owned = InvokeTakeOwnership(item.FullName);
            if (!owned)
            {
                if (!string.IsNullOrEmpty(_lastOwnershipError)) first.Message = (first.Message + " " + _lastOwnershipError).Trim();
                else first.Message = (first.Message + " Не удалось изменить владельца или права доступа.").Trim();
                return first;
            }
            RemovalResult second = RemoveItemCounted(item);
            long totalBytes = first.Bytes + second.Bytes;
            int totalCount = 0;
            if (first.TotalCount > 0) totalCount = first.TotalCount;
            else if (second.TotalCount > 0) totalCount = second.TotalCount;
            if (second.Ok)
            {
                return new RemovalResult
                {
                    Ok = true,
                    Bytes = totalBytes,
                    Message = "",
                    AccessDenied = false,
                    Count = totalCount,
                    TotalCount = totalCount
                };
            }
            string path = item.FullName;
            bool isContainer = false;
            try { isContainer = Directory.Exists(path); } catch { }
            if (!isContainer)
            {
                try { if ((item.Attributes & FileAttributes.Directory) != 0) isContainer = true; } catch { }
            }
            if (isContainer && PathExists(path))
            {
                TreeReparseResult treeNow = FindTreeReparse(path);
                if (treeNow.HasReparse)
                {
                    second.Message = "После смены владельца внутри папки обнаружена символическая ссылка или точка подключения — рекурсивное удаление отменено.";
                    second.AccessDenied = false;
                }
                else if (treeNow.Complete)
                {
                    long remBefore = treeNow.Bytes;
                    bool deletedByDotNet = false;
                    try
                    {
                        Directory.Delete(path, true);
                        deletedByDotNet = !PathExists(path);
                    }
                    catch
                    {
                        deletedByDotNet = !PathExists(path);
                        if (!deletedByDotNet)
                        {
                            TreeReparseResult afterTree = FindTreeReparse(path);
                            if (afterTree.Complete && !afterTree.HasReparse)
                            {
                                long delta = remBefore - afterTree.Bytes;
                                if (delta > 0) second.Bytes += delta;
                            }
                        }
                    }
                    if (deletedByDotNet)
                    {
                        return new RemovalResult
                        {
                            Ok = true,
                            Bytes = totalBytes + remBefore,
                            Message = "",
                            AccessDenied = false,
                            Count = totalCount,
                            TotalCount = totalCount
                        };
                    }
                }
            }
            long finalBytes = first.Bytes + second.Bytes;
            return new RemovalResult
            {
                Ok = false,
                Bytes = finalBytes,
                Message = ("Не удалось удалить после смены владельца: " + second.Message).Trim(),
                AccessDenied = second.AccessDenied,
                Count = 0,
                TotalCount = totalCount
            };
        }

        public static List<CleanupTarget> GetCategoryTargets(CleanupCategory def)
        {
            List<CleanupTarget> targets = new List<CleanupTarget>();
            string kind = def.Kind ?? "";
            if (kind == "browsercache")
            {
                string local = LocalAppData;
                string[] roots = new string[]
                {
                    Path.Combine(local, "Google", "Chrome", "User Data"),
                    Path.Combine(local, "Microsoft", "Edge", "User Data"),
                    Path.Combine(local, "Yandex", "YandexBrowser", "User Data"),
                    Path.Combine(local, "BraveSoftware", "Brave-Browser", "User Data")
                };
                string[] cacheSubs = new string[]
                {
                    "Cache", "Code Cache", "GPUCache", "GrShaderCache",
                    "GrShaderCache\\GPUCache", "DawnCache", "DawnGraphiteCache",
                    "DawnWebGPUCache", "Service Worker\\CacheStorage", "Service Worker\\ScriptCache"
                };
                foreach (string root in roots)
                {
                    if (string.IsNullOrEmpty(root)) continue;
                    try { if (!Directory.Exists(root)) continue; } catch { continue; }
                    if (TestPathIsReparse(root)) continue;
                    List<DirectoryInfo> profiles = new List<DirectoryInfo>();
                    try
                    {
                        foreach (DirectoryInfo di in new DirectoryInfo(root).GetDirectories())
                        {
                            try
                            {
                                if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                                if (di.Name == "Default" || di.Name.StartsWith("Profile ", StringComparison.OrdinalIgnoreCase))
                                    profiles.Add(di);
                            }
                            catch { }
                        }
                    }
                    catch { }
                    foreach (DirectoryInfo pr in profiles)
                    {
                        if (TestPathIsReparse(pr.FullName)) continue;
                        foreach (string sub in cacheSubs)
                        {
                            string p = Path.Combine(pr.FullName, sub);
                            if (TestPathIsReparse(p)) continue;
                            try
                            {
                                if (Directory.Exists(p))
                                {
                                    targets.Add(new CleanupTarget { Mode = "all", Path = p, Cutoff = null });
                                }
                            }
                            catch { }
                        }
                    }
                }
                try
                {
                    string ffRoot = Path.Combine(local, "Mozilla", "Firefox", "Profiles");
                    if (Directory.Exists(ffRoot) && !TestPathIsReparse(ffRoot))
                    {
                        foreach (DirectoryInfo pr in new DirectoryInfo(ffRoot).GetDirectories())
                        {
                            try
                            {
                                if ((pr.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                                string p = Path.Combine(pr.FullName, "cache2");
                                if (TestPathIsReparse(p)) continue;
                                if (Directory.Exists(p))
                                {
                                    targets.Add(new CleanupTarget { Mode = "all", Path = p, Cutoff = null });
                                }
                            }
                            catch { }
                        }
                    }
                }
                catch { }
                return targets;
            }
            if (kind == "old")
            {
                DateTime cut = DateTime.Now.AddHours(-def.Hours).ToUniversalTime();
                foreach (string p in def.Paths ?? new string[0])
                {
                    if (string.IsNullOrEmpty(p)) continue;
                    if (TestPathIsReparse(p)) continue;
                    targets.Add(new CleanupTarget { Mode = "old", Path = p, Cutoff = cut });
                }
                return targets;
            }
            if (kind == "cachefiles")
            {
                DateTime cut = DateTime.Now.AddDays(-def.Days).ToUniversalTime();
                foreach (string p in def.Paths ?? new string[0])
                {
                    if (string.IsNullOrEmpty(p)) continue;
                    if (TestPathIsReparse(p)) continue;
                    targets.Add(new CleanupTarget { Mode = "cachefiles", Path = p, Cutoff = cut });
                }
                return targets;
            }
            if (kind == "all")
            {
                foreach (string p in def.Paths ?? new string[0])
                {
                    if (string.IsNullOrEmpty(p)) continue;
                    if (TestPathIsReparse(p)) continue;
                    targets.Add(new CleanupTarget { Mode = "all", Path = p, Cutoff = null });
                }
                return targets;
            }
            return targets;
        }

        private static void ScanDirectoryAll(string path, out long bytes, out int count)
        {
            bytes = 0;
            count = 0;
            if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return;
            Stack<string> stack = new Stack<string>();
            stack.Push(path);
            while (stack.Count > 0)
            {
                string dir = stack.Pop();
                string[] files = null;
                try { files = Directory.GetFiles(dir); } catch { files = null; }
                if (files != null)
                {
                    foreach (string file in files)
                    {
                        try
                        {
                            FileInfo fi = new FileInfo(file);
                            if ((fi.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            bytes += fi.Length;
                            count++;
                        }
                        catch { }
                    }
                }
                string[] subs = null;
                try { subs = Directory.GetDirectories(dir); } catch { subs = null; }
                if (subs != null)
                {
                    foreach (string sub in subs)
                    {
                        try
                        {
                            DirectoryInfo di = new DirectoryInfo(sub);
                            if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            stack.Push(di.FullName);
                        }
                        catch { }
                    }
                }
            }
        }

        private static void ScanOldFilesNative(string path, DateTime cutoffUtc, out long bytes, out int count)
        {
            bytes = 0;
            count = 0;
            if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return;
            DateTime cut = ToUtc(cutoffUtc);
            Stack<string> stack = new Stack<string>();
            stack.Push(path);
            while (stack.Count > 0)
            {
                string dir = stack.Pop();
                FileInfo[] files = null;
                try { files = new DirectoryInfo(dir).GetFiles(); } catch { files = null; }
                if (files != null)
                {
                    foreach (FileInfo fi in files)
                    {
                        try
                        {
                            if ((fi.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            if (fi.LastWriteTimeUtc < cut)
                            {
                                bytes += fi.Length;
                                count++;
                            }
                        }
                        catch { }
                    }
                }
                DirectoryInfo[] subs = null;
                try { subs = new DirectoryInfo(dir).GetDirectories(); } catch { subs = null; }
                if (subs != null)
                {
                    foreach (DirectoryInfo di in subs)
                    {
                        try
                        {
                            if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                            stack.Push(di.FullName);
                        }
                        catch { }
                    }
                }
            }
        }

        private static bool IsThumbCacheFile(FileInfo fi)
        {
            return Regex.IsMatch(fi.Name, "^(thumbcache|iconcache)_.*\\.db$", RegexOptions.IgnoreCase);
        }

        public static MeasureResult MeasureCategory(CleanupCategory def)
        {
            bool accessDenied = false;
            bool unknown = false;
            string errText = "";
            if (def.Kind == "recycle")
            {
                RecycleInfo ri = GetRecycleInfo();
                if (!string.IsNullOrEmpty(ri.Error))
                {
                    unknown = true;
                    errText = ri.Error;
                }
                return new MeasureResult
                {
                    Bytes = ri.Bytes,
                    Count = ri.Count,
                    AccessDenied = false,
                    Unknown = unknown,
                    Error = errText
                };
            }
            long bytes = 0;
            int count = 0;
            foreach (CleanupTarget t in GetCategoryTargets(def))
            {
                if (t == null || string.IsNullOrEmpty(t.Path)) continue;
                if (TestPathIsReparse(t.Path)) { unknown = true; continue; }
                try
                {
                    if (t.Mode == "old")
                    {
                        DateTime cut = ToUtc(t.Cutoff ?? DateTime.UtcNow);
                        ScanOldFilesNative(t.Path, cut, out long b, out int c);
                        bytes += b;
                        count += c;
                        if (!TestDirectoryListable(t.Path)) { accessDenied = true; unknown = true; }
                    }
                    else if (t.Mode == "all")
                    {
                        try
                        {
                            ScanDirectoryAll(t.Path, out long b2, out int c2);
                            bytes += b2;
                            count += c2;
                        }
                        catch (Exception ex)
                        {
                            if (IsAccessDeniedException(ex)) accessDenied = true;
                            unknown = true;
                        }
                        if (!TestDirectoryListable(t.Path)) { accessDenied = true; unknown = true; }
                    }
                    else if (t.Mode == "cachefiles")
                    {
                        try
                        {
                            if (Directory.Exists(t.Path))
                            {
                                DateTime cut = ToUtc(t.Cutoff ?? DateTime.UtcNow);
                                foreach (string file in Directory.GetFiles(t.Path))
                                {
                                    FileInfo fi = new FileInfo(file);
                                    if (IsThumbCacheFile(fi) && fi.LastWriteTimeUtc < cut && (fi.Attributes & FileAttributes.ReparsePoint) == 0)
                                    {
                                        bytes += fi.Length;
                                        count++;
                                    }
                                }
                            }
                        }
                        catch (Exception ex)
                        {
                            if (IsAccessDeniedException(ex)) accessDenied = true;
                            unknown = true;
                        }
                    }
                }
                catch (Exception ex)
                {
                    if (IsAccessDeniedException(ex)) accessDenied = true;
                    unknown = true;
                }
            }
            return new MeasureResult { Bytes = bytes, Count = count, AccessDenied = accessDenied, Unknown = unknown, Error = "" };
        }

        public static TargetResult ClearTarget(CleanupTarget target)
        {
            TargetResult result = new TargetResult();
            if (target == null || string.IsNullOrEmpty(target.Path)) return result;
            string path = target.Path;
            if (!PathExists(path)) return result;
            if (TestPathIsReparse(path)) { result.Skipped = true; return result; }
            if (target.Mode == "old")
            {
                DateTime cut = ToUtc(target.Cutoff ?? DateTime.UtcNow);
                OldTreeData tree = GetOldTreeData(path, cut);
                if (tree.AccessDenied)
                {
                    result.AccessDenied = true;
                    result.Fail++;
                    if (result.Errors.Count < 3)
                    {
                        string where = path;
                        if (!string.IsNullOrEmpty(tree.InaccessiblePath)) where = path + " (" + tree.InaccessiblePath + ")";
                        result.Errors.Add("Нет доступа к части папки: " + where);
                    }
                }
                foreach (FileInfo f in tree.Files)
                {
                    RemovalResult r = RemoveProtectedItem(f);
                    result.Bytes += r.Bytes;
                    if (r.Ok)
                    {
                        int c = r.Count;
                        if (c <= 0) c = 1;
                        result.Ok += c;
                    }
                    else
                    {
                        result.Fail++;
                        if (r.AccessDenied) result.AccessDenied = true;
                        if (result.Errors.Count < 3 && !string.IsNullOrEmpty(r.Message))
                            result.Errors.Add(f.FullName + ": " + r.Message);
                    }
                    try { Application.DoEvents(); } catch { }
                }
                for (int i = tree.Dirs.Count - 1; i >= 0; i--)
                {
                    try
                    {
                        DirectoryInfo d = tree.Dirs[i];
                        if (d != null && !string.IsNullOrEmpty(d.FullName))
                        {
                            string dp = d.FullName;
                            if (!TestPathIsReparse(dp))
                            {
                                if (Directory.Exists(dp)) Directory.Delete(dp, false);
                            }
                        }
                    }
                    catch { }
                }
                return result;
            }
            List<FileSystemInfo> items = new List<FileSystemInfo>();
            if (target.Mode == "all")
            {
                try
                {
                    items.AddRange(new DirectoryInfo(path).GetFileSystemInfos());
                }
                catch (Exception ex)
                {
                    if (IsAccessDeniedException(ex)) result.AccessDenied = true;
                    result.Errors.Add(path + ": " + ex.Message);
                    result.Fail = 1;
                    return result;
                }
            }
            else if (target.Mode == "cachefiles")
            {
                try
                {
                    DateTime cut = ToUtc(target.Cutoff ?? DateTime.UtcNow);
                    foreach (string file in Directory.GetFiles(path))
                    {
                        FileInfo fi = new FileInfo(file);
                        if (IsThumbCacheFile(fi) && fi.LastWriteTimeUtc < cut && (fi.Attributes & FileAttributes.ReparsePoint) == 0)
                            items.Add(fi);
                    }
                }
                catch (Exception ex)
                {
                    if (IsAccessDeniedException(ex)) result.AccessDenied = true;
                    result.Errors.Add(path + ": " + ex.Message);
                    result.Fail = 1;
                    return result;
                }
            }
            foreach (FileSystemInfo item in items)
            {
                RemovalResult r = RemoveProtectedItem(item);
                result.Bytes += r.Bytes;
                if (r.Ok)
                {
                    int c = r.Count;
                    if (c <= 0) c = 1;
                    result.Ok += c;
                }
                else
                {
                    result.Fail++;
                    if (r.AccessDenied) result.AccessDenied = true;
                    if (result.Errors.Count < 3 && !string.IsNullOrEmpty(r.Message))
                        result.Errors.Add(item.FullName + ": " + r.Message);
                }
                try { Application.DoEvents(); } catch { }
            }
            return result;
        }

        public static ClearResult ClearCategory(CleanupCategory def)
        {
            if (def.Kind == "recycle")
            {
                RecycleInfo before = GetRecycleInfo();
                if (!string.IsNullOrEmpty(before.Error))
                {
                    return new ClearResult { Ok = 0, Fail = 1, Bytes = 0, Empty = false, Error = before.Error };
                }
                if (before.Count == 0)
                {
                    return new ClearResult { Ok = 0, Fail = 0, Bytes = 0, Empty = true };
                }
                int rc = Native.EmptyRecycleBin(IntPtr.Zero, null);
                bool clearOk = rc == 0;
                string clearErr = clearOk ? "" : "Не удалось очистить корзину (код " + rc + ").";
                Thread.Sleep(100);
                RecycleInfo after = GetRecycleInfo();
                if (!string.IsNullOrEmpty(after.Error))
                {
                    if (clearOk)
                    {
                        return new ClearResult { Ok = before.Count, Fail = 0, Bytes = before.Bytes, Empty = false };
                    }
                    return new ClearResult { Ok = 0, Fail = 1, Bytes = 0, Empty = false, Error = clearErr };
                }
                int removedCount = before.Count - after.Count;
                if (removedCount < 0) removedCount = 0;
                long removedBytes = before.Bytes - after.Bytes;
                if (removedBytes < 0) removedBytes = 0;
                if (clearOk && after.Count == 0)
                {
                    return new ClearResult { Ok = before.Count, Fail = 0, Bytes = before.Bytes, Empty = false };
                }
                if (clearOk)
                {
                    return new ClearResult
                    {
                        Ok = removedCount,
                        Fail = after.Count,
                        Bytes = removedBytes,
                        Empty = false,
                        Error = "Часть элементов корзины не удалось удалить (возможно, они используются другой программой)."
                    };
                }
                return new ClearResult { Ok = removedCount, Fail = 1, Bytes = removedBytes, Empty = false, Error = clearErr };
            }
            int ok = 0;
            int fail = 0;
            long freed = 0;
            bool accessDenied = false;
            List<string> errors = new List<string>();
            foreach (CleanupTarget t in GetCategoryTargets(def))
            {
                TargetResult r = ClearTarget(t);
                ok += r.Ok;
                fail += r.Fail;
                freed += r.Bytes;
                if (r.AccessDenied) accessDenied = true;
                foreach (string e in r.Errors)
                {
                    if (errors.Count < 3) errors.Add(e);
                }
            }
            ClearResult res = new ClearResult { Ok = ok, Fail = fail, Bytes = freed, Empty = false, AccessDenied = accessDenied };
            if (errors.Count > 0) res.Error = string.Join("; ", errors.ToArray());
            return res;
        }

        public static ClearResult ClearOldInDir(string path, DateTime cutoff)
        {
            ClearResult res = new ClearResult();
            if (string.IsNullOrWhiteSpace(path)) return res;
            if (!PathExists(path)) return res;
            if (TestPathIsReparse(path)) return res;
            DateTime cut = ToUtc(cutoff);
            OldTreeData tree = GetOldTreeData(path, cut);
            foreach (FileInfo f in tree.Files)
            {
                RemovalResult r = RemoveProtectedItem(f);
                res.Bytes += r.Bytes;
                if (r.Ok)
                {
                    int c = r.Count;
                    if (c <= 0) c = 1;
                    res.Ok += c;
                }
                else res.Fail++;
                try { Application.DoEvents(); } catch { }
            }
            for (int i = tree.Dirs.Count - 1; i >= 0; i--)
            {
                try
                {
                    DirectoryInfo d = tree.Dirs[i];
                    if (d != null && !string.IsNullOrEmpty(d.FullName))
                    {
                        string dp = d.FullName;
                        if (!TestPathIsReparse(dp))
                        {
                            if (Directory.Exists(dp)) Directory.Delete(dp, false);
                        }
                    }
                }
                catch { }
            }
            res.AccessDenied = tree.AccessDenied;
            return res;
        }

        public static long GetWindowsOldBytes()
        {
            try
            {
                string p = SystemHealth.GetSystemDriveRoot() + "\\Windows.old";
                if (TestPathIsReparse(p)) return 0;
                if (Directory.Exists(p))
                {
                    ScanDirectoryAll(p, out long b, out int c);
                    return b;
                }
            }
            catch { }
            return 0;
        }
    }
}
