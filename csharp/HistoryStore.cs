using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace MultiClean
{
    public static class HistoryStore
    {
        public const int MaxEntries = 200;
        private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();

        public static string HistoryPath
        {
            get
            {
                return Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "MultiClean",
                    "history.jsonl");
            }
        }

        private static Mutex EnterMutex()
        {
            try
            {
                Mutex m = new Mutex(false, @"Local\MultiCleanHistory");
                bool acquired = false;
                try { acquired = m.WaitOne(2000); }
                catch (AbandonedMutexException) { acquired = true; }
                if (acquired) return m;
                try { m.Dispose(); } catch { }
                return null;
            }
            catch { return null; }
        }

        private static void ExitMutex(Mutex m)
        {
            if (m != null)
            {
                try { m.ReleaseMutex(); } catch { }
                try { m.Dispose(); } catch { }
            }
        }

        private static List<string> ReadLines()
        {
            List<string> result = new List<string>();
            try
            {
                if (File.Exists(HistoryPath))
                {
                    foreach (string line in File.ReadAllLines(HistoryPath, Encoding.UTF8))
                    {
                        if (line != null && line.Trim().Length > 0) result.Add(line);
                    }
                }
            }
            catch { }
            return result;
        }

        private static void WriteLines(List<string> lines)
        {
            string path = HistoryPath;
            string dir = Path.GetDirectoryName(path);
            if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
            UTF8Encoding utf8 = new UTF8Encoding(false);
            if (lines == null) lines = new List<string>();
            string tmp = path + ".tmp." + System.Diagnostics.Process.GetCurrentProcess().Id;
            try
            {
                File.WriteAllLines(tmp, lines.ToArray(), utf8);
                if (File.Exists(path))
                {
                    try { File.Replace(tmp, path, null); }
                    catch
                    {
                        File.Copy(tmp, path, true);
                        try { File.Delete(tmp); } catch { }
                    }
                }
                else
                {
                    File.Move(tmp, path);
                }
            }
            catch
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                throw;
            }
        }

        private static string JsonString(string s)
        {
            return Json.Serialize(s ?? "");
        }

        public static void AddHistoryEntry(string action, long freed, int ok, int fail, string details)
        {
            Mutex m = EnterMutex();
            try
            {
                DateTime now = DateTime.Now;
                string json =
                    "{\"time\":" + JsonString(now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)) +
                    ",\"timeUtc\":" + JsonString(now.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture)) +
                    ",\"timeWithOffset\":" + JsonString(now.ToString("yyyy-MM-ddTHH:mm:sszzz", CultureInfo.InvariantCulture)) +
                    ",\"action\":" + JsonString(action) +
                    ",\"freed\":" + freed.ToString(CultureInfo.InvariantCulture) +
                    ",\"ok\":" + ok.ToString(CultureInfo.InvariantCulture) +
                    ",\"fail\":" + fail.ToString(CultureInfo.InvariantCulture) +
                    ",\"details\":" + JsonString(details) + "}";
                List<string> lines = ReadLines();
                lines.Add(json);
                if (lines.Count > MaxEntries)
                {
                    lines.RemoveRange(0, lines.Count - MaxEntries);
                }
                WriteLines(lines);
            }
            catch { }
            finally { ExitMutex(m); }
        }

        private static string GetValue(Dictionary<string, object> obj, string key)
        {
            if (obj == null) return "";
            foreach (KeyValuePair<string, object> kv in obj)
            {
                if (string.Equals(kv.Key, key, StringComparison.OrdinalIgnoreCase))
                    return kv.Value == null ? "" : Convert.ToString(kv.Value, CultureInfo.InvariantCulture);
            }
            return "";
        }

        private static long GetLong(Dictionary<string, object> obj, string key)
        {
            string s = GetValue(obj, key);
            long.TryParse(s, NumberStyles.Any, CultureInfo.InvariantCulture, out long v);
            return v;
        }

        private static int GetInt(Dictionary<string, object> obj, string key)
        {
            string s = GetValue(obj, key);
            int.TryParse(s, NumberStyles.Any, CultureInfo.InvariantCulture, out int v);
            return v;
        }

        public static List<HistoryEntry> GetHistoryEntries()
        {
            List<HistoryEntry> parsed = new List<HistoryEntry>();
            Mutex m = EnterMutex();
            try
            {
                foreach (string line in ReadLines())
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    try
                    {
                        Dictionary<string, object> obj = Json.Deserialize<Dictionary<string, object>>(line);
                        if (obj == null) continue;
                        parsed.Add(new HistoryEntry
                        {
                            Time = GetValue(obj, "time"),
                            TimeUtc = GetValue(obj, "timeUtc"),
                            TimeWithOffset = GetValue(obj, "timeWithOffset"),
                            Action = GetValue(obj, "action"),
                            Freed = GetLong(obj, "freed"),
                            Ok = GetInt(obj, "ok"),
                            Fail = GetInt(obj, "fail"),
                            Details = GetValue(obj, "details")
                        });
                    }
                    catch { }
                }
            }
            catch { }
            finally { ExitMutex(m); }
            if (parsed.Count > MaxEntries) parsed.RemoveRange(0, parsed.Count - MaxEntries);
            return parsed;
        }

        public static void ClearHistoryFile()
        {
            Mutex m = EnterMutex();
            try
            {
                if (File.Exists(HistoryPath)) File.Delete(HistoryPath);
            }
            catch { }
            finally { ExitMutex(m); }
        }
    }
}
