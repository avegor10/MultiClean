using System;
using System.Collections.Generic;
using System.IO;

namespace MultiClean
{
    public static class AppInfo
    {
        public const string Name = "MultiClean";
        public const string Version = "3.1.0";
        public const string WindowTitle = "MultiClean 3.1.0 — здоровье и очистка Windows";
    }

    public class OsInfo
    {
        public string Name { get; set; }
        public string Build { get; set; }
    }

    public class DriveStats
    {
        public long Total { get; set; }
        public long Free { get; set; }
    }

    public class MemoryInfo
    {
        public double Total { get; set; }
        public double Used { get; set; }
        public int Pct { get; set; }
    }

    public class UptimeInfo
    {
        public long Seconds { get; set; }
        public string Text { get; set; }
        public int Days { get; set; }
    }

    public class SystemDiskInfo
    {
        public string Model { get; set; }
        public string Media { get; set; }
    }

    public class HealthStaticInfo
    {
        public string OsName { get; set; }
        public string OsBuild { get; set; }
        public string CpuName { get; set; }
        public int CpuCores { get; set; }
        public int CpuThreads { get; set; }
        public int CpuSpeedMhz { get; set; }
        public string GpuNames { get; set; }
        public string DiskModel { get; set; }
        public string DiskMedia { get; set; }
        public string LastUpdate { get; set; }
    }

    public class HealthData
    {
        public int Score { get; set; }
        public string Status { get; set; }
        public List<string> Recommendations { get; set; }
        public long DiskTotal { get; set; }
        public long DiskFree { get; set; }
        public int DiskFreePct { get; set; }
        public string DiskModel { get; set; }
        public string DiskMedia { get; set; }
        public double RamTotal { get; set; }
        public double RamUsed { get; set; }
        public int RamPct { get; set; }
        public string CpuName { get; set; }
        public int CpuCores { get; set; }
        public int CpuThreads { get; set; }
        public int CpuSpeedMhz { get; set; }
        public int? CpuLoad { get; set; }
        public string GpuNames { get; set; }
        public string OsName { get; set; }
        public string OsBuild { get; set; }
        public string LastUpdate { get; set; }
        public long UptimeSeconds { get; set; }
        public string UptimeText { get; set; }
        public int UptimeDays { get; set; }
        public bool? Defender { get; set; }
        public bool? Firewall { get; set; }
        public bool PendingReboot { get; set; }
        public bool WindowsOld { get; set; }
        public string Network { get; set; }
        public List<string> TopProcesses { get; set; }

        public HealthData()
        {
            Recommendations = new List<string>();
            TopProcesses = new List<string>();
            Status = "";
            DiskModel = "";
            DiskMedia = "";
            CpuName = "";
            GpuNames = "";
            OsName = "Windows";
            OsBuild = "";
            LastUpdate = "";
            UptimeText = "";
            Network = "";
        }
    }

    public class CleanupCategory
    {
        public string Key { get; set; }
        public string Title { get; set; }
        public string Hint { get; set; }
        public bool Admin { get; set; }
        public bool Default { get; set; }
        public bool Danger { get; set; }
        public string Kind { get; set; }
        public double Hours { get; set; }
        public double Days { get; set; }
        public string[] Paths { get; set; }
    }

    public class CleanupTarget
    {
        public string Mode { get; set; }
        public string Path { get; set; }
        public DateTime? Cutoff { get; set; }
    }

    public class MeasureResult
    {
        public long Bytes { get; set; }
        public int Count { get; set; }
        public bool AccessDenied { get; set; }
        public bool Unknown { get; set; }
        public string Error { get; set; }

        public MeasureResult() { Error = ""; }
    }

    public class TargetResult
    {
        public int Ok { get; set; }
        public int Fail { get; set; }
        public long Bytes { get; set; }
        public List<string> Errors { get; set; }
        public bool AccessDenied { get; set; }
        public bool Skipped { get; set; }

        public TargetResult() { Errors = new List<string>(); }
    }

    public class ClearResult
    {
        public int Ok { get; set; }
        public int Fail { get; set; }
        public long Bytes { get; set; }
        public bool Empty { get; set; }
        public string Error { get; set; }
        public bool AccessDenied { get; set; }

        public ClearResult() { Error = ""; }
    }

    public class RemovalResult
    {
        public bool Ok { get; set; }
        public long Bytes { get; set; }
        public string Message { get; set; }
        public bool AccessDenied { get; set; }
        public int Count { get; set; }
        public int TotalCount { get; set; }

        public RemovalResult() { Message = ""; }
    }

    public class TreeReparseResult
    {
        public bool Complete { get; set; }
        public bool HasReparse { get; set; }
        public string ReparsePath { get; set; }
        public bool AccessDenied { get; set; }
        public string InaccessiblePath { get; set; }
        public long Bytes { get; set; }
        public int FileCount { get; set; }
        public bool Exists { get; set; }

        public TreeReparseResult()
        {
            Complete = true;
            ReparsePath = "";
            InaccessiblePath = "";
        }
    }

    public class OldTreeData
    {
        public List<FileInfo> Files { get; set; }
        public List<DirectoryInfo> Dirs { get; set; }
        public long Bytes { get; set; }
        public int Count { get; set; }
        public bool AccessDenied { get; set; }
        public string InaccessiblePath { get; set; }

        public OldTreeData()
        {
            Files = new List<FileInfo>();
            Dirs = new List<DirectoryInfo>();
            InaccessiblePath = "";
        }
    }

    public class RecycleInfo
    {
        public int Count { get; set; }
        public long Bytes { get; set; }
        public string Error { get; set; }

        public RecycleInfo() { Error = ""; }
    }

    public class HistoryEntry
    {
        public string Time { get; set; }
        public string TimeUtc { get; set; }
        public string TimeWithOffset { get; set; }
        public string Action { get; set; }
        public long Freed { get; set; }
        public int Ok { get; set; }
        public int Fail { get; set; }
        public string Details { get; set; }

        public HistoryEntry()
        {
            Time = "";
            TimeUtc = "";
            TimeWithOffset = "";
            Action = "";
            Details = "";
        }
    }

    public class PowerPlanInfo
    {
        public string Guid { get; set; }
        public string Name { get; set; }
        public bool Active { get; set; }

        public PowerPlanInfo()
        {
            Guid = "";
            Name = "";
        }
    }

    public class SetPlanResult
    {
        public bool Ok { get; set; }
        public string Message { get; set; }
        public bool NotFound { get; set; }

        public SetPlanResult() { Message = ""; }
    }

    public class TrimResult
    {
        public int Trimmed { get; set; }
        public long FreedBytes { get; set; }
        public double Before { get; set; }
        public double After { get; set; }
    }
}
