using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace MultiClean
{
    public static class PowerAndMemory
    {
        public const string PowerPlanBalanced = "381b4222-f694-41f0-9685-ff5bb260df2e";
        public const string PowerPlanHigh = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c";

        private static bool RunPowercfg(string args, out string output, out int exitCode)
        {
            output = "";
            exitCode = -1;
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = "powercfg.exe";
                psi.Arguments = args;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                try
                {
                    Encoding oem = Encoding.GetEncoding(CultureInfo.CurrentCulture.TextInfo.OEMCodePage);
                    psi.StandardOutputEncoding = oem;
                    psi.StandardErrorEncoding = oem;
                }
                catch { }
                using (Process p = Process.Start(psi))
                {
                    if (p == null) return false;
                    string stdout = "";
                    string stderr = "";
                    try { stdout = p.StandardOutput.ReadToEnd(); } catch { }
                    try { stderr = p.StandardError.ReadToEnd(); } catch { }
                    p.WaitForExit();
                    exitCode = p.ExitCode;
                    output = (stdout + "\n" + stderr).Trim();
                    return true;
                }
            }
            catch { return false; }
        }

        public static List<PowerPlanInfo> GetPowerPlans()
        {
            List<PowerPlanInfo> list = new List<PowerPlanInfo>();
            try
            {
                if (!RunPowercfg("/list", out string outText, out int code)) return list;
                if (code != 0 || string.IsNullOrEmpty(outText)) return list;
                Regex guidRx = new Regex("([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})");
                Regex nameRx = new Regex("\\(([^()]*)\\)");
                foreach (string line in outText.Split(new char[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries))
                {
                    Match gm = guidRx.Match(line);
                    if (!gm.Success) continue;
                    string guid = gm.Groups[1].Value.ToLowerInvariant();
                    string name = "";
                    Match nm = nameRx.Match(line);
                    if (nm.Success) name = nm.Groups[1].Value.Trim();
                    bool active = Regex.IsMatch(line.TrimEnd(), "\\*\\s*$");
                    list.Add(new PowerPlanInfo { Guid = guid, Name = name, Active = active });
                }
            }
            catch { }
            return list;
        }

        public static PowerPlanInfo GetActivePowerPlan()
        {
            try
            {
                if (RunPowercfg("/getactivescheme", out string outText, out int code) && code == 0 && !string.IsNullOrEmpty(outText))
                {
                    string s = outText.Trim();
                    Match m = Regex.Match(s, "([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\\s*(?:\\((.*)\\))?");
                    if (m.Success)
                    {
                        string guid = m.Groups[1].Value;
                        string name = "";
                        if (m.Groups[2].Success && !string.IsNullOrEmpty(m.Groups[2].Value))
                            name = m.Groups[2].Value.Trim().TrimEnd('*').Trim();
                        return new PowerPlanInfo { Guid = guid, Name = name, Active = true };
                    }
                }
            }
            catch { }
            return new PowerPlanInfo { Guid = "", Name = "Неизвестно", Active = false };
        }

        public static SetPlanResult SetPowerPlan(string guid)
        {
            SetPlanResult res = new SetPlanResult();
            if (string.IsNullOrWhiteSpace(guid))
            {
                res.Ok = false;
                res.Message = "Не указан идентификатор схемы питания.";
                return res;
            }
            string g = guid.Trim().Trim('{', '}').ToLowerInvariant();
            List<PowerPlanInfo> plans = GetPowerPlans();
            if (plans.Count > 0)
            {
                PowerPlanInfo found = null;
                foreach (PowerPlanInfo p in plans)
                {
                    if (p.Guid == g) { found = p; break; }
                }
                if (found == null)
                {
                    string msg = "Схема питания с указанным идентификатором не найдена в системе.";
                    if (g == PowerPlanHigh) msg = "Схема питания «Высокая производительность» не найдена в системе. Возможно, она скрыта или недоступна на этом компьютере.";
                    else if (g == PowerPlanBalanced) msg = "Схема питания «Сбалансированная» не найдена в системе.";
                    res.Ok = false;
                    res.Message = msg;
                    res.NotFound = true;
                    return res;
                }
            }
            try
            {
                if (!RunPowercfg("/setactive " + g, out string text, out int code))
                {
                    res.Ok = false;
                    res.Message = "Не удалось запустить powercfg.";
                    return res;
                }
                if (code != 0)
                {
                    if (string.IsNullOrEmpty(text)) text = "powercfg завершился с кодом " + code + ".";
                    res.Ok = false;
                    res.Message = text;
                    return res;
                }
                PowerPlanInfo active = GetActivePowerPlan();
                if (!string.IsNullOrEmpty(active.Guid) && active.Guid.ToLowerInvariant() != g)
                {
                    res.Ok = false;
                    res.Message = "План питания не изменился: активной осталась другая схема.";
                    return res;
                }
                res.Ok = true;
                res.Message = "";
                return res;
            }
            catch (Exception ex)
            {
                res.Ok = false;
                res.Message = ex.Message;
                return res;
            }
        }

        public static TrimResult InvokeRamTrim()
        {
            MemoryInfo before = SystemHealth.GetMemoryInfo();
            int trimmed = 0;
            long reportedFreed = 0;
            bool trimOk = false;
            try
            {
                reportedFreed = Native.TrimWorkingSets(out trimmed);
                trimOk = true;
            }
            catch { }
            Thread.Sleep(250);
            MemoryInfo after = SystemHealth.GetMemoryInfo();
            long freed = reportedFreed;
            if (freed < 0) freed = 0;
            if (!trimOk)
            {
                long freedByMem = (long)((before.Used - after.Used) * 1073741824.0);
                if (freedByMem < 0) freedByMem = 0;
                freed = freedByMem;
            }
            return new TrimResult { Trimmed = trimmed, FreedBytes = freed, Before = before.Used, After = after.Used };
        }
    }
}
