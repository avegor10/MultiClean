using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace MultiClean
{
    public partial class MainForm
    {
        private Color GetLogColor(string kind)
        {
            try
            {
                string key = null;
                switch (kind)
                {
                    case "ok": key = "LogOk"; break;
                    case "warn": key = "LogWarn"; break;
                    case "err": key = "LogErr"; break;
                    case "head": key = "LogHead"; break;
                    case "info": key = "LogInfo"; break;
                }
                if (key != null && Theme.Palette.ContainsKey(key)) return Theme.Hex(Theme.Palette[key]);
            }
            catch { }
            bool light = !Theme.DarkTheme;
            switch (kind)
            {
                case "ok": return light ? Color.FromArgb(21, 128, 61) : Color.FromArgb(110, 231, 183);
                case "warn": return light ? Color.FromArgb(180, 83, 9) : Color.FromArgb(252, 211, 77);
                case "err": return light ? Color.FromArgb(185, 28, 28) : Color.FromArgb(248, 113, 113);
                case "head": return light ? Color.FromArgb(29, 78, 216) : Color.FromArgb(125, 211, 252);
                default:
                    if (_txtLog != null) return _txtLog.ForeColor;
                    try
                    {
                        if (Theme.Palette.ContainsKey("LogText")) return Theme.Hex(Theme.Palette["LogText"]);
                    }
                    catch { }
                    return Color.FromArgb(201, 209, 217);
            }
        }

        private void WriteLog(string message, string kind = "info")
        {
            if (_txtLog == null) return;
            string line = "[" + DateTime.Now.ToString("HH:mm:ss") + "] " + message;
            _logEntries.Add(new LogEntry { Text = line, Kind = kind });
            Color col = GetLogColor(kind);
            _txtLog.SelectionStart = _txtLog.TextLength;
            _txtLog.SelectionLength = 0;
            _txtLog.SelectionColor = col;
            _txtLog.AppendText(line + "\r\n");
            _txtLog.ScrollToCaret();
        }

        private void RenderLog()
        {
            if (_txtLog == null) return;
            try
            {
                _txtLog.Clear();
                foreach (LogEntry e in _logEntries)
                {
                    if (e == null) continue;
                    Color col = GetLogColor(e.Kind);
                    _txtLog.SelectionStart = _txtLog.TextLength;
                    _txtLog.SelectionLength = 0;
                    _txtLog.SelectionColor = col;
                    _txtLog.AppendText(e.Text + "\r\n");
                }
                _txtLog.ScrollToCaret();
            }
            catch { }
        }

        private void SetPage(string key)
        {
            if (!_pages.ContainsKey(key)) return;
            _activePage = key;
            foreach (KeyValuePair<string, Panel> kv in _pages)
            {
                kv.Value.Visible = (kv.Key == key);
            }
            foreach (KeyValuePair<string, RoundButton> kv in _navButtons)
            {
                RoundButton nb = kv.Value;
                nb.Active = (kv.Key == key);
                Theme.ApplyButtonTheme(nb, "Nav");
            }
            PageInfo def = PageDefs[key];
            _lblPageTitle.Text = def.Title;
            _lblPageSub.Text = def.Subtitle;
            if (key == "overview")
            {
                try
                {
                    if (!_busy) RefreshHealthIfStale();
                    UpdateOverview();
                }
                catch { }
            }
            else if (key == "history")
            {
                try { UpdateHistoryView(); } catch { }
            }
            else if (key == "optimize")
            {
                try { UpdateGameView(); } catch { }
            }
            else if (key == "disk")
            {
                try { UpdateDiskView(); } catch { }
            }
        }

        private bool RefreshHealthIfStale()
        {
            bool stale = true;
            if (_lastHealth != null && _lastHealthAt.HasValue)
            {
                try
                {
                    if ((DateTime.Now - _lastHealthAt.Value).TotalSeconds <= 120) stale = false;
                }
                catch { stale = true; }
            }
            if (!stale) return false;
            try
            {
                _lastHealth = SystemHealth.GetHealthData();
                _lastHealthAt = DateTime.Now;
                return true;
            }
            catch { return false; }
        }

        private void UpdateOverview()
        {
            HealthData h = _lastHealth;
            if (h == null) return;
            const double GB = 1073741824.0;
            int usedPct = 0;
            if (h.DiskTotal > 0) usedPct = (int)Math.Round((h.DiskTotal - h.DiskFree) / (double)h.DiskTotal * 100);
            _statValues["Disk"].Text = string.Format("{0:N1} ГБ", h.DiskFree / GB);
            _statSubs["Disk"].Text = string.Format("свободно из {0:N0} ГБ • занято {1}%", h.DiskTotal / GB, usedPct);
            _statBars["Disk"].Value = usedPct;

            _statValues["Ram"].Text = string.Format("{0:N1} ГБ", h.RamUsed);
            _statSubs["Ram"].Text = string.Format("используется из {0:N1} ГБ • {1}%", h.RamTotal, h.RamPct);
            _statBars["Ram"].Value = h.RamPct;

            if (h.CpuLoad.HasValue) _statValues["Cpu"].Text = h.CpuLoad.Value + "%";
            else _statValues["Cpu"].Text = "—";
            _statSubs["Cpu"].Text = "текущая загрузка процессора";
            _statBars["Cpu"].Value = h.CpuLoad.HasValue ? h.CpuLoad.Value : 0;

            _statValues["Uptime"].Text = h.UptimeText;
            _statSubs["Uptime"].Text = h.OsName + " • " + h.OsBuild;

            _gauge.Value = h.Score;
            _gauge.Caption = h.Status;

            List<string> d = new List<string>();
            d.Add("Компьютер");
            d.Add("  Процессор: " + h.CpuName + " • " + h.CpuCores + " ядер / " + h.CpuThreads + " потоков");
            if (h.CpuSpeedMhz > 0) d.Add("  Частота: до " + Math.Round(h.CpuSpeedMhz / 1000.0, 2) + " ГГц");
            d.Add("  Видеокарта: " + h.GpuNames);
            d.Add("  Память: " + h.RamUsed + " из " + h.RamTotal + " ГБ (" + h.RamPct + "%)");
            d.Add("");
            d.Add("Диск и система");
            d.Add("  Диск C: " + Math.Round(h.DiskFree / GB, 1) + " ГБ свободно (" + h.DiskFreePct + "%)");
            if (!string.IsNullOrEmpty(h.DiskModel)) d.Add("  Модель: " + h.DiskModel);
            d.Add("  ОС: " + h.OsName + " • сборка " + h.OsBuild);
            if (!string.IsNullOrEmpty(h.LastUpdate)) d.Add("  Последнее обновление: " + h.LastUpdate);
            d.Add("  Аптайм: " + h.UptimeText);
            d.Add("");
            d.Add("Сеть и безопасность");
            d.Add("  Сеть: " + h.Network);
            if (!h.Defender.HasValue) d.Add("  Защита Windows: нет данных");
            else if (h.Defender.Value) d.Add("  Защита в реальном времени: включена");
            else d.Add("  Защита в реальном времени: выключена");
            if (!h.Firewall.HasValue) d.Add("  Брандмауэр: нет данных");
            else if (h.Firewall.Value) d.Add("  Брандмауэр: включён");
            else d.Add("  Брандмауэр: выключен");
            d.Add("");
            d.Add("Крупнейшие процессы (память)");
            foreach (string p in h.TopProcesses) d.Add("  • " + p);

            _detailsBox.Text = string.Join("\r\n", d.ToArray());
            _recsBox.Text = string.Join("\r\n", h.Recommendations.Select(r => "• " + r).ToArray());
            _lblOverviewUpdated.Text = "Обновлено: " + DateTime.Now.ToString("HH:mm:ss");
            UpdateRamLabel();
        }

        private void UpdateRamLabel()
        {
            try
            {
                MemoryInfo m = SystemHealth.GetMemoryInfo();
                _ramInfoLabel.Text = string.Format("Используется {0} из {1} ГБ ({2}%)", m.Used, m.Total, m.Pct);
            }
            catch { }
        }

        private void UpdateCleanSummary()
        {
            long total = 0;
            int selCount = 0;
            foreach (CleanupCategory def in CleanupEngine.Categories)
            {
                ThemedCheckBox cb;
                if (!_optChecks.TryGetValue(def.Key, out cb) || cb == null || !cb.Checked || !cb.Enabled) continue;
                if (def.Admin && !CleanupEngine.IsAdmin) continue;
                selCount++;
                long sz;
                if (_lastSizes.TryGetValue(def.Key, out sz)) total += sz;
            }
            _lblCleanSummary.Text = string.Format(
                "Отмечено категорий: {0}. Всего можно освободить: {1}. Ничего не удаляется без подтверждения.",
                selCount, SystemHealth.FormatBytes(total));
        }

        private void UpdateCleanSizes()
        {
            foreach (CleanupCategory def in CleanupEngine.Categories)
            {
                Label sz;
                if (_optSizes.TryGetValue(def.Key, out sz) && sz != null)
                {
                    string cur = sz.Text;
                    if (cur == "…" || cur == "") sz.Text = "0 Б";
                }
            }
            _lblCleanUpdated.Text = "Обновлено: " + DateTime.Now.ToString("HH:mm:ss");
            UpdateCleanSummary();
        }

        private void UpdateHistoryView()
        {
            List<HistoryEntry> entries = HistoryStore.GetHistoryEntries();
            long totalFreed = 0;
            foreach (HistoryEntry e in entries)
            {
                try { totalFreed += e.Freed; } catch { }
            }
            _historySummary.Text = string.Format("Всего освобождено: {0} • операций: {1}",
                SystemHealth.FormatBytes(totalFreed), entries.Count);
            if (entries.Count == 0)
            {
                _historyBox.Text = "Пока нет записей об очистке. Запустите очистку на вкладке «Очистка» — результат появится здесь.";
                return;
            }
            List<string> lines = new List<string>();
            int i = 0;
            foreach (HistoryEntry e in entries.OrderByDescending(x => x.Time ?? ""))
            {
                if (i >= 40) break;
                string details = string.IsNullOrEmpty(e.Details) ? "" : " • " + e.Details;
                lines.Add(string.Format("{0}  {1} — освобождено {2}, объектов: {3}{4}",
                    e.Time, e.Action, SystemHealth.FormatBytes((double)e.Freed), e.Ok, details));
                i++;
            }
            _historyBox.Text = string.Join("\r\n", lines.ToArray());
        }

        private void UpdateGameView()
        {
            try
            {
                PowerPlanInfo pp = PowerAndMemory.GetActivePowerPlan();
                string name = pp.Name ?? "";
                if (string.IsNullOrEmpty(name) || name == "Неизвестно")
                {
                    if (!string.IsNullOrEmpty(pp.Guid)) name = pp.Guid;
                    else name = "Неизвестно (не удалось определить)";
                }
                _powerPlanLabel.Text = "Текущий план питания: " + name;
            }
            catch
            {
                _powerPlanLabel.Text = "Текущий план питания: Неизвестно (не удалось определить)";
            }
            UpdateRamLabel();
        }

        private bool ShowConfirmClean(string[] keys)
        {
            Dictionary<string, CleanupCategory> map = new Dictionary<string, CleanupCategory>();
            foreach (CleanupCategory def in CleanupEngine.Categories) map[def.Key] = def;
            List<string> titles = new List<string>();
            bool hasDanger = false;
            bool adminNeeded = false;
            long est = 0;
            foreach (string k in keys)
            {
                CleanupCategory def;
                if (!map.TryGetValue(k, out def)) continue;
                string t = def.Title;
                if (def.Admin && !CleanupEngine.IsAdmin) { t += " (нужны права администратора)"; adminNeeded = true; }
                if (def.Danger) { t += " (БЕЗВОЗВРАТНО)"; hasDanger = true; }
                titles.Add(t);
                long sz;
                if (_lastSizes.TryGetValue(k, out sz)) est += sz;
            }
            string msg = "Будет очищено:\r\n• " + string.Join("\r\n• ", titles.ToArray());
            if (hasDanger) msg += "\r\n\r\nВнимание: содержимое корзины будет удалено безвозвратно!";
            if (adminNeeded && !CleanupEngine.IsAdmin) msg += "\r\n\r\nЧасть пунктов требует прав администратора — они будут пропущены.";
            if (est > 0) msg += "\r\n\r\nОценка объёма: " + SystemHealth.FormatBytes(est);
            msg += "\r\n\r\nПродолжить?";
            DialogResult ans = MessageBox.Show(this, msg, "MultiClean — подтверждение",
                MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
            return ans == DialogResult.Yes;
        }

        private void ShowDoneClean(long freed, int ok, int fail)
        {
            string msg = "Очистка завершена.\r\n\r\nОсвобождено: " + SystemHealth.FormatBytes(freed) + "\r\nУдалено объектов: " + ok;
            if (fail > 0)
            {
                msg += "\r\nПропущено: " + fail + "\r\n\r\nНекоторые файлы не удалось удалить: они защищены системой или используются ею. Перезагрузите компьютер и повторите очистку.";
            }
            MessageBox.Show(this, msg, "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }

        private void SetButtonsEnabled(bool enabled)
        {
            foreach (RoundButton nb in _navButtons.Values)
            {
                try { nb.Enabled = enabled; } catch { }
            }
            try { if (_btnScan != null) _btnScan.Enabled = enabled; } catch { }
            try { if (_btnClean != null) _btnClean.Enabled = enabled; } catch { }
            try { if (_btnOpenTemp != null) _btnOpenTemp.Enabled = enabled; } catch { }
            try { if (_btnRefreshOverview != null) _btnRefreshOverview.Enabled = enabled; } catch { }
            try { if (_btnClearHistory != null) _btnClearHistory.Enabled = enabled; } catch { }
            try { if (_btnGameOn != null) _btnGameOn.Enabled = enabled; } catch { }
            try { if (_btnGameOff != null) _btnGameOff.Enabled = enabled; } catch { }
            try { if (_btnRamTrim != null) _btnRamTrim.Enabled = enabled; } catch { }
            try { if (_btnAdmin != null) _btnAdmin.Enabled = enabled; } catch { }
            try { if (_btnTheme != null) _btnTheme.Enabled = enabled; } catch { }
            try { if (_btnDiskScan != null) _btnDiskScan.Enabled = enabled; } catch { }
            try { if (_diskCombo != null) _diskCombo.Enabled = enabled; } catch { }
            try { if (_btnDiskUp != null) _btnDiskUp.Enabled = enabled && !string.IsNullOrEmpty(_diskCurrentPath) && GetParentDiskPath(_diskCurrentPath) != null; } catch { }
            try { if (_btnDiskOpen != null) _btnDiskOpen.Enabled = enabled && !string.IsNullOrEmpty(_diskCurrentPath); } catch { }
            try { if (_btnDiskCancel != null) _btnDiskCancel.Enabled = !enabled && _diskScanning; } catch { }
        }

        private void RunCleanup()
        {
            if (_busy) return;
            List<string> chosen = new List<string>();
            foreach (CleanupCategory def in CleanupEngine.Categories)
            {
                ThemedCheckBox cb;
                if (_optChecks.TryGetValue(def.Key, out cb) && cb != null && cb.Checked && cb.Enabled)
                    chosen.Add(def.Key);
            }
            if (chosen.Count == 0)
            {
                MessageBox.Show(this, "Отметьте хотя бы один пункт для очистки.", "MultiClean",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            if (!ShowConfirmClean(chosen.ToArray())) return;

            _busy = true;
            SetButtonsEnabled(false);
            long totalFreed = 0;
            int totalOk = 0;
            int totalFail = 0;
            Dictionary<string, CleanupCategory> map = new Dictionary<string, CleanupCategory>();
            foreach (CleanupCategory def in CleanupEngine.Categories) map[def.Key] = def;
            List<string> names = new List<string>();
            foreach (string k in chosen) names.Add(map[k].Title);
            WriteLog("━━ Начало очистки: " + string.Join(", ", names.ToArray()), "head");
            try
            {
                try
                {
                    foreach (string k in chosen)
                    {
                        CleanupCategory def = map[k];
                        _lblCleanStatus.Text = "Очищаю: " + def.Title + "…";
                        Application.DoEvents();
                        try
                        {
                            ClearResult r = CleanupEngine.ClearCategory(def);
                            totalOk += r.Ok;
                            totalFail += r.Fail;
                            totalFreed += r.Bytes;
                            if (r.Empty)
                            {
                                WriteLog(def.Title + ": уже пусто.", "info");
                            }
                            else if (!string.IsNullOrEmpty(r.Error))
                            {
                                string friendly = CleanupEngine.GetFriendlyCleanError(r.Error);
                                WriteLog(string.Format("{0}: удалено {1}, пропущено {2}, освобождено {3}. {4}",
                                    def.Title, r.Ok, r.Fail, SystemHealth.FormatBytes(r.Bytes), friendly), "warn");
                            }
                            else
                            {
                                string logKind = "ok";
                                if (r.Fail > 0 && r.Ok > 0) logKind = "warn";
                                else if (r.Fail > 0 && r.Ok == 0) logKind = "err";
                                WriteLog(string.Format("{0}: удалено {1}, пропущено {2}, освобождено {3}.",
                                    def.Title, r.Ok, r.Fail, SystemHealth.FormatBytes(r.Bytes)), logKind);
                            }
                        }
                        catch (Exception ex)
                        {
                            WriteLog(def.Title + ": ошибка — " + ex.Message, "err");
                        }
                    }
                }
                catch (Exception ex)
                {
                    WriteLog("Очистка прервана: " + ex.Message, "err");
                }

                foreach (string k in chosen)
                {
                    CleanupCategory def = map[k];
                    try
                    {
                        MeasureResult m = CleanupEngine.MeasureCategory(def);
                        _lastSizes[k] = m.Bytes;
                        if (def.Kind == "recycle" && m.Count == 0) _optSizes[k].Text = "пусто";
                        else _optSizes[k].Text = SystemHealth.FormatBytes(m.Bytes);
                    }
                    catch { }
                    Application.DoEvents();
                }
                HistoryStore.AddHistoryEntry("Очистка", totalFreed, totalOk, totalFail, string.Join(", ", names.ToArray()));
                string summary = "Готово! Освобождено: " + SystemHealth.FormatBytes(totalFreed) +
                    " (объектов: " + totalOk + ", пропущено: " + totalFail + ")";
                WriteLog("━━ " + summary, "head");
                _lblCleanStatus.Text = summary;
                try { UpdateCleanSizes(); UpdateHistoryView(); } catch { }
                ShowDoneClean(totalFreed, totalOk, totalFail);
                _lastHealthAt = null;
                BeginInvoke((Action)delegate
                {
                    try { RefreshHealthIfStale(); UpdateOverview(); UpdateRamLabel(); } catch { }
                });
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void InvokeScan()
        {
            if (_busy) return;
            _busy = true;
            SetButtonsEnabled(false);
            _lblCleanStatus.Text = "Сканирую категории…";
            Application.DoEvents();
            try
            {
                try
                {
                    foreach (CleanupCategory def in CleanupEngine.Categories)
                    {
                        _optSizes[def.Key].Text = "…";
                    }
                    Application.DoEvents();
                    foreach (CleanupCategory def in CleanupEngine.Categories)
                    {
                        if (def.Admin && !CleanupEngine.IsAdmin)
                        {
                            _optSizes[def.Key].Text = "нужны права администратора";
                            _lastSizes.Remove(def.Key);
                            Application.DoEvents();
                            continue;
                        }
                        try
                        {
                            MeasureResult m = CleanupEngine.MeasureCategory(def);
                            _lastSizes[def.Key] = m.Bytes;
                            _optSizes[def.Key].Text = SystemHealth.FormatBytes(m.Bytes);
                        }
                        catch
                        {
                            _lastSizes.Remove(def.Key);
                            _optSizes[def.Key].Text = "ошибка";
                        }
                        Application.DoEvents();
                    }
                    WriteLog("Анализ обновлён.", "ok");
                    _lblCleanStatus.Text = "Готово. Отметьте нужные пункты и нажмите «Очистить выбранное».";
                    UpdateCleanSizes();
                }
                catch (Exception ex)
                {
                    WriteLog("Ошибка сканирования: " + ex.Message, "err");
                    _lblCleanStatus.Text = "Ошибка сканирования.";
                }
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void InvokeGameMode()
        {
            if (_busy) return;
            _busy = true;
            SetButtonsEnabled(false);
            _lblGameStatus.Text = "Включаю игровой режим…";
            Application.DoEvents();
            try
            {
                SetPlanResult res = PowerAndMemory.SetPowerPlan(PowerAndMemory.PowerPlanHigh);
                if (!res.Ok)
                {
                    if (!CleanupEngine.IsAdmin)
                        _lblGameStatus.Text = "Не удалось переключить план питания (нужны права администратора).";
                    else
                        _lblGameStatus.Text = "Не удалось переключить план питания: " + res.Message;
                    WriteLog("Игровой режим: ошибка переключения плана — " + res.Message, "err");
                    return;
                }
                TrimResult trim = PowerAndMemory.InvokeRamTrim();
                _lblGameStatus.Text = "Игровой режим включён. Освобождено " + SystemHealth.FormatBytes(trim.FreedBytes) + " RAM.";
                UpdateGameView();
                UpdateHistoryView();
                WriteLog("Игровой режим: план «Высокая производительность», освобождено " + SystemHealth.FormatBytes(trim.FreedBytes) + " RAM.", "ok");
                HistoryStore.AddHistoryEntry("Игровой режим", trim.FreedBytes, 1, 0, "план питания + RAM");
                _lastHealthAt = null;
                BeginInvoke((Action)delegate
                {
                    try { RefreshHealthIfStale(); UpdateOverview(); UpdateRamLabel(); } catch { }
                });
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void InvokeNormalMode()
        {
            if (_busy) return;
            _busy = true;
            SetButtonsEnabled(false);
            _lblGameStatus.Text = "Возвращаю обычный режим…";
            Application.DoEvents();
            try
            {
                SetPlanResult res = PowerAndMemory.SetPowerPlan(PowerAndMemory.PowerPlanBalanced);
                if (!res.Ok)
                {
                    if (!CleanupEngine.IsAdmin)
                        _lblGameStatus.Text = "Не удалось вернуть сбалансированный план питания (нужны права администратора).";
                    else
                        _lblGameStatus.Text = "Не удалось вернуть сбалансированный план питания: " + res.Message;
                    WriteLog("Обычный режим: ошибка — " + res.Message, "err");
                    return;
                }
                _lblGameStatus.Text = "Обычный режим: сбалансированный план питания.";
                UpdateGameView();
                UpdateHistoryView();
                WriteLog("План питания возвращён на «Сбалансированную».", "ok");
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void InvokeRamFree()
        {
            if (_busy) return;
            _busy = true;
            SetButtonsEnabled(false);
            _lblRamStatus.Text = "Освобождаю память…";
            Application.DoEvents();
            try
            {
                TrimResult trim = PowerAndMemory.InvokeRamTrim();
                _lblRamStatus.Text = string.Format("Освобождено {0} RAM, затронуто процессов: {1}.",
                    SystemHealth.FormatBytes(trim.FreedBytes), trim.Trimmed);
                UpdateRamLabel();
                UpdateHistoryView();
                WriteLog(string.Format("Освобождение RAM: {0}, процессов: {1}.",
                    SystemHealth.FormatBytes(trim.FreedBytes), trim.Trimmed), "ok");
                HistoryStore.AddHistoryEntry("Освобождение RAM", trim.FreedBytes, trim.Trimmed, 0, "EmptyWorkingSet");
                _lastHealthAt = null;
                BeginInvoke((Action)delegate
                {
                    try { RefreshHealthIfStale(); UpdateOverview(); UpdateRamLabel(); } catch { }
                });
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void StartOverviewTimer()
        {
            if (_overviewTimer != null) return;
            _overviewTimer = new System.Windows.Forms.Timer();
            _overviewTimer.Interval = 1000;
            _overviewTimer.Tick += OverviewTimer_Tick;
            _overviewTimer.Start();
        }

        private void OverviewTimer_Tick(object sender, EventArgs e)
        {
            if (_busy) return;
            try
            {
                MemoryInfo m = SystemHealth.GetMemoryInfo();
                int? cpu = null;
                try
                {
                    double c = Native.GetCpuLoad();
                    if (c >= 0) cpu = (int)Math.Round(c);
                }
                catch { }
                if (cpu.HasValue) _chart.AddSample(cpu.Value, m.Pct);
                _statValues["Ram"].Text = string.Format("{0:N1} ГБ", m.Used);
                _statSubs["Ram"].Text = string.Format("используется из {0:N1} ГБ • {1}%", m.Total, m.Pct);
                _statBars["Ram"].Value = m.Pct;
                if (cpu.HasValue)
                {
                    _statValues["Cpu"].Text = cpu.Value + "%";
                    _statBars["Cpu"].Value = cpu.Value;
                }
            }
            catch { }
        }

        private string GetParentDiskPath(string path)
        {
            try
            {
                if (string.IsNullOrWhiteSpace(path)) return null;
                string trimmed = path.TrimEnd('\\');
                if (trimmed.Length <= 2) return null;
                DirectoryInfo parent = Directory.GetParent(path);
                if (parent != null) return parent.FullName;
                string dir = Path.GetDirectoryName(trimmed);
                return string.IsNullOrEmpty(dir) ? null : dir;
            }
            catch { return null; }
        }

        private void UpdateDiskView()
        {
            if (_diskScanning) return;
            if (string.IsNullOrEmpty(_diskCurrentPath))
            {
                DriveItem d = _diskCombo != null ? _diskCombo.SelectedItem as DriveItem : null;
                if (d != null && _lblDiskPath != null) _lblDiskPath.Text = "Выбран диск " + d.Path + " — нажмите «Сканировать».";
                if (_btnDiskUp != null) _btnDiskUp.Enabled = false;
                if (_btnDiskOpen != null) _btnDiskOpen.Enabled = false;
                return;
            }
            if (!_busy)
            {
                if (_btnDiskUp != null) _btnDiskUp.Enabled = GetParentDiskPath(_diskCurrentPath) != null;
                if (_btnDiskOpen != null) _btnDiskOpen.Enabled = true;
            }
        }

        private void DiskCombo_SelectedIndexChanged(object sender, EventArgs e)
        {
            if (_diskScanning || _busy) return;
            _diskCurrentPath = "";
            if (_diskFoldersList != null) _diskFoldersList.Items.Clear();
            if (_diskFilesList != null) _diskFilesList.Items.Clear();
            if (_lblDiskStatus != null) _lblDiskStatus.Text = "Готово к сканированию";
            UpdateDiskView();
        }

        private void BtnDiskScan_Click(object sender, EventArgs e)
        {
            if (_busy || _diskScanning) return;
            DriveItem d = _diskCombo != null ? _diskCombo.SelectedItem as DriveItem : null;
            if (d == null || string.IsNullOrEmpty(d.Path))
            {
                MessageBox.Show(this, "Выберите диск для анализа.", "MultiClean", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            StartDiskScan(d.Path);
        }

        private void BtnDiskCancel_Click(object sender, EventArgs e)
        {
            if (_diskScanCts != null && !_diskScanCts.IsCancellationRequested)
            {
                _diskScanCts.Cancel();
                if (_lblDiskStatus != null) _lblDiskStatus.Text = "Отмена…";
                if (_btnDiskCancel != null) _btnDiskCancel.Enabled = false;
            }
        }

        private void BtnDiskUp_Click(object sender, EventArgs e)
        {
            if (_busy || _diskScanning || string.IsNullOrEmpty(_diskCurrentPath)) return;
            string parent = GetParentDiskPath(_diskCurrentPath);
            if (parent != null) StartDiskScan(parent);
        }

        private void OpenDiskInExplorer(string folder, string selectFile)
        {
            try
            {
                if (!string.IsNullOrEmpty(selectFile) && File.Exists(selectFile))
                {
                    Process.Start("explorer.exe", "/select,\"" + selectFile + "\"");
                }
                else if (!string.IsNullOrEmpty(folder) && Directory.Exists(folder))
                {
                    Process.Start("explorer.exe", "\"" + folder + "\"");
                }
                else
                {
                    Process.Start("explorer.exe");
                }
            }
            catch (Exception ex)
            {
                WriteLog("Не удалось открыть Проводник: " + ex.Message, "warn");
            }
        }

        private void BtnDiskOpen_Click(object sender, EventArgs e)
        {
            if (_busy || _diskScanning) return;
            DiskEntry fe = _diskFilesList != null ? _diskFilesList.SelectedItem as DiskEntry : null;
            DiskEntry de = _diskFoldersList != null ? _diskFoldersList.SelectedItem as DiskEntry : null;
            if (fe != null && File.Exists(fe.FullPath)) OpenDiskInExplorer(null, fe.FullPath);
            else if (de != null && Directory.Exists(de.FullPath)) OpenDiskInExplorer(de.FullPath, null);
            else OpenDiskInExplorer(_diskCurrentPath, null);
        }

        private void DiskFoldersList_DoubleClick(object sender, EventArgs e)
        {
            if (_busy || _diskScanning || _diskFoldersList == null) return;
            DiskEntry entry = _diskFoldersList.SelectedItem as DiskEntry;
            if (entry != null && entry.IsDirectory && Directory.Exists(entry.FullPath)) StartDiskScan(entry.FullPath);
        }

        private void DiskFilesList_DoubleClick(object sender, EventArgs e)
        {
            if (_busy || _diskScanning || _diskFilesList == null) return;
            DiskEntry entry = _diskFilesList.SelectedItem as DiskEntry;
            if (entry != null && File.Exists(entry.FullPath)) OpenDiskInExplorer(null, entry.FullPath);
        }

        private async void StartDiskScan(string path)
        {
            if (_diskScanning || _busy || string.IsNullOrEmpty(path)) return;
            if (!Directory.Exists(path))
            {
                if (_lblDiskStatus != null) _lblDiskStatus.Text = "Папка недоступна";
                return;
            }
            _diskScanning = true;
            _busy = true;
            _diskCurrentPath = path;
            if (_diskFoldersList != null) _diskFoldersList.Items.Clear();
            if (_diskFilesList != null) _diskFilesList.Items.Clear();
            _lblDiskPath.Text = "Текущая папка: " + path + " • идёт сканирование…";
            _lblDiskStatus.Text = "Сканирую…";
            if (_diskProgress != null) { _diskProgress.Visible = true; _diskProgress.Style = ProgressBarStyle.Marquee; }
            SetButtonsEnabled(false);
            if (_btnDiskCancel != null) _btnDiskCancel.Enabled = true;
            CancellationTokenSource cts = new CancellationTokenSource();
            _diskScanCts = cts;
            try
            {
                DiskScanResult result = await Task.Run(delegate
                {
                    return DiskAnalyzer.ScanFolder(path, cts.Token, delegate (long files, string cur)
                    {
                        try
                        {
                            if (!IsHandleCreated || IsDisposed) return;
                            string shown = cur ?? "";
                            if (shown.Length > 65) shown = "…" + shown.Substring(shown.Length - 64);
                            BeginInvoke((Action)delegate
                            {
                                if (!_diskScanning || _lblDiskPath == null) return;
                                _lblDiskPath.Text = "Сканирую: файлов " + files.ToString("N0") + " • " + shown;
                            });
                        }
                        catch { }
                    });
                });
                if (!_diskScanning || _diskScanCts != cts) return;
                _diskCurrentPath = string.IsNullOrEmpty(result.RootPath) ? path : result.RootPath;
                if (result.Cancelled)
                {
                    _lblDiskStatus.Text = "Отменено";
                    _lblDiskPath.Text = "Текущая папка: " + path + " • сканирование отменено";
                }
                else
                {
                    if (_diskFoldersList != null)
                    {
                        foreach (DiskEntry entry in result.Folders) _diskFoldersList.Items.Add(entry);
                    }
                    if (_diskFilesList != null)
                    {
                        foreach (DiskEntry file in result.Files) _diskFilesList.Items.Add(file);
                    }
                    _lblDiskPath.Text = "Текущая папка: " + _diskCurrentPath + " • размер: " + SystemHealth.FormatBytes(result.TotalSize);
                    _lblDiskStatus.Text = "Готово • файлов: " + result.FilesScanned.ToString("N0") + (result.Errors > 0 ? " • нет доступа: " + result.Errors : "");
                    if (result.Folders.Count == 0 && result.Files.Count == 0) _lblDiskStatus.Text = "Папка пуста или нет доступа";
                }
            }
            catch (OperationCanceledException)
            {
                _lblDiskStatus.Text = "Отменено";
            }
            catch (Exception ex)
            {
                _lblDiskStatus.Text = "Ошибка сканирования";
                WriteLog("Ошибка анализа диска: " + ex.Message, "err");
            }
            finally
            {
                if (_diskScanCts == cts) _diskScanCts = null;
                try { cts.Dispose(); } catch { }
                _diskScanning = false;
                if (_diskProgress != null) { _diskProgress.Visible = false; _diskProgress.Style = ProgressBarStyle.Continuous; }
                _busy = false;
                SetButtonsEnabled(true);
                UpdateDiskView();
            }
        }

        private void DiskList_DrawItem(object sender, DrawItemEventArgs e)
        {
            ListBox lb = sender as ListBox;
            if (lb == null || e.Index < 0 || e.Index >= lb.Items.Count) return;
            DiskEntry entry = lb.Items[e.Index] as DiskEntry;
            if (entry == null) return;
            bool folders = ReferenceEquals(lb, _diskFoldersList);
            bool selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected;
            Color bg = selected ? Theme.Color("NavActiveBg") : Theme.Color("Card");
            Color fg = Theme.Color("Text");
            using (SolidBrush brush = new SolidBrush(bg)) e.Graphics.FillRectangle(brush, e.Bounds);
            int width = lb.ClientSize.Width;
            int y = e.Bounds.Y;
            int h = e.Bounds.Height;
            if (folders)
            {
                Rectangle nameRect = new Rectangle(8, y, Math.Max(20, width - 200), h);
                TextRenderer.DrawText(e.Graphics, entry.Name ?? "", lb.Font, nameRect, fg,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
                Rectangle sizeRect = new Rectangle(width - 190, y, 95, h);
                TextRenderer.DrawText(e.Graphics, SystemHealth.FormatBytes(entry.Size), lb.Font, sizeRect, fg,
                    TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
                Rectangle pctRect = new Rectangle(width - 86, y, 76, h);
                TextRenderer.DrawText(e.Graphics, entry.Percent.ToString("0.#") + "%", lb.Font, pctRect, Theme.Color("Muted"),
                    TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            }
            else
            {
                Rectangle nameRect = new Rectangle(8, y, Math.Max(20, width - 116), h);
                TextRenderer.DrawText(e.Graphics, entry.Name ?? "", lb.Font, nameRect, fg,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
                Rectangle sizeRect = new Rectangle(width - 108, y, 100, h);
                TextRenderer.DrawText(e.Graphics, SystemHealth.FormatBytes(entry.Size), lb.Font, sizeRect, fg,
                    TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            }
            using (Pen pen = new Pen(Theme.Color("Border"), 1f))
            {
                e.Graphics.DrawLine(pen, e.Bounds.Left + 4, e.Bounds.Bottom - 1, e.Bounds.Right - 4, e.Bounds.Bottom - 1);
            }
        }

        private void BtnAdmin_Click(object sender, EventArgs e)
        {
            if (_busy) return;
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Application.ExecutablePath;
                psi.UseShellExecute = true;
                psi.Verb = "runas";
                Process.Start(psi);
                Close();
            }
            catch
            {
                MessageBox.Show(this, "Запуск от администратора отменён или не удался.", "MultiClean",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
        }

        private void BtnTheme_Click(object sender, EventArgs e)
        {
            if (_busy) return;
            Theme.DarkTheme = !Theme.DarkTheme;
            Theme.SaveSettings();
            ApplyTheme();
            UpdateBadge();
            RenderLog();
            try { UpdateOverview(); } catch { }
        }

        private void BtnRefreshOverview_Click(object sender, EventArgs e)
        {
            if (_busy) return;
            _busy = true;
            SetButtonsEnabled(false);
            _lblOverviewUpdated.Text = "Идёт анализ…";
            Application.DoEvents();
            try
            {
                _lastHealth = SystemHealth.GetHealthData();
                _lastHealthAt = DateTime.Now;
                UpdateOverview();
            }
            catch (Exception ex)
            {
                WriteLog("Ошибка анализа: " + ex.Message, "err");
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void BtnScan_Click(object sender, EventArgs e)
        {
            if (!_busy) InvokeScan();
        }

        private void BtnClean_Click(object sender, EventArgs e)
        {
            if (!_busy) RunCleanup();
        }

        private void BtnOpenTemp_Click(object sender, EventArgs e)
        {
            if (_busy) return;
            try
            {
                string temp = Environment.GetEnvironmentVariable("TEMP");
                Process.Start("explorer.exe", "\"" + temp + "\"");
            }
            catch { }
        }

        private void BtnGameOn_Click(object sender, EventArgs e)
        {
            if (!_busy) InvokeGameMode();
        }

        private void BtnGameOff_Click(object sender, EventArgs e)
        {
            if (!_busy) InvokeNormalMode();
        }

        private void BtnRamTrim_Click(object sender, EventArgs e)
        {
            if (!_busy) InvokeRamFree();
        }

        private void BtnClearHistory_Click(object sender, EventArgs e)
        {
            if (_busy) return;
            DialogResult ans = MessageBox.Show(this, "Удалить историю очисток? Это действие необратимо.",
                "MultiClean — подтверждение", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2);
            if (ans != DialogResult.Yes) return;
            _busy = true;
            SetButtonsEnabled(false);
            try
            {
                HistoryStore.ClearHistoryFile();
                bool stillExists = false;
                try { stillExists = File.Exists(HistoryStore.HistoryPath); } catch { }
                if (stillExists)
                {
                    WriteLog("Не удалось удалить файл истории — он занят или защищён.", "err");
                    MessageBox.Show(this, "Не удалось удалить историю: файл занят или защищён.", "MultiClean",
                        MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                else
                {
                    WriteLog("История очисток удалена.", "ok");
                }
                UpdateHistoryView();
            }
            catch (Exception ex)
            {
                WriteLog("Не удалось очистить историю: " + ex.Message, "err");
                MessageBox.Show(this, "Не удалось очистить историю.", "MultiClean",
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
            finally
            {
                _busy = false;
                SetButtonsEnabled(true);
            }
        }

        private void MainForm_FormClosing(object sender, FormClosingEventArgs e)
        {
            if (_busy)
            {
                e.Cancel = true;
                try { _lblCleanStatus.Text = "Идёт операция, пожалуйста подождите…"; } catch { }
                try { Activate(); } catch { }
                MessageBox.Show(this, "Идёт операция. Дождитесь её завершения, затем закройте окно.", "MultiClean",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            try
            {
                if (_overviewTimer != null)
                {
                    _overviewTimer.Stop();
                    _overviewTimer.Dispose();
                    _overviewTimer = null;
                }
            }
            catch { }
        }

        private void MainForm_Shown(object sender, EventArgs e)
        {
            try { WindowState = FormWindowState.Normal; BringToFront(); Activate(); } catch { }
            UpdateBadge();
            if (CleanupEngine.IsAdmin)
                WriteLog("Запущено с правами администратора — доступны все пункты очистки.", "ok");
            else
                WriteLog("Запущено от имени пользователя. Пункты с пометкой «нужен администратор» отключены — нажмите кнопку вверху, чтобы перезапустить MultiClean с правами.", "warn");
            WriteLog("Ничего не удаляется без вашего подтверждения.", "info");

            DriveStats drive = SystemHealth.GetDriveStats();
            MemoryInfo mem = SystemHealth.GetMemoryInfo();
            UptimeInfo up = SystemHealth.GetUptimeInfo();
            OsInfo os = SystemHealth.GetOsInfo();
            int? cpuQuick = null;
            try
            {
                double c = Native.GetCpuLoad();
                if (c >= 0) cpuQuick = (int)Math.Round(c);
            }
            catch { }
            int quickFreePct = 0;
            if (drive.Total > 0) quickFreePct = (int)Math.Round((double)drive.Free / drive.Total * 100);
            int quickUsedPct = 100 - quickFreePct;

            HealthData quick = new HealthData
            {
                Score = 0,
                Status = "Анализ…",
                Recommendations = new List<string> { "Анализ системы выполняется…" },
                DiskTotal = drive.Total,
                DiskFree = drive.Free,
                DiskFreePct = quickFreePct,
                DiskModel = "",
                DiskMedia = "",
                RamTotal = mem.Total,
                RamUsed = mem.Used,
                RamPct = mem.Pct,
                CpuName = "",
                CpuCores = 0,
                CpuThreads = 0,
                CpuSpeedMhz = 0,
                CpuLoad = cpuQuick,
                GpuNames = "",
                OsName = os.Name,
                OsBuild = os.Build,
                LastUpdate = "",
                UptimeSeconds = up.Seconds,
                UptimeText = up.Text,
                UptimeDays = up.Days,
                Defender = null,
                Firewall = null,
                PendingReboot = false,
                WindowsOld = false,
                Network = "",
                TopProcesses = new List<string>()
            };
            _lastHealth = quick;
            _lastHealthAt = null;
            try
            {
                _statValues["Disk"].Text = string.Format("{0:N1} ГБ", drive.Free / 1073741824.0);
                _statSubs["Disk"].Text = string.Format("свободно из {0:N0} ГБ • занято {1}%", drive.Total / 1073741824.0, quickUsedPct);
                _statBars["Disk"].Value = quickUsedPct;
                _statValues["Ram"].Text = string.Format("{0:N1} ГБ", mem.Used);
                _statSubs["Ram"].Text = string.Format("используется из {0:N1} ГБ • {1}%", mem.Total, mem.Pct);
                _statBars["Ram"].Value = mem.Pct;
                if (cpuQuick.HasValue)
                {
                    _statValues["Cpu"].Text = cpuQuick.Value + "%";
                    _statBars["Cpu"].Value = cpuQuick.Value;
                }
                else
                {
                    _statValues["Cpu"].Text = "—";
                    _statBars["Cpu"].Value = 0;
                }
                _statSubs["Cpu"].Text = "текущая загрузка процессора";
                _statValues["Uptime"].Text = up.Text;
                _statSubs["Uptime"].Text = os.Name + " • " + os.Build;
                _gauge.Value = 0;
                _gauge.Caption = "Анализ…";
                _detailsBox.Text = "Анализ системы выполняется…";
                _recsBox.Text = "Анализ системы выполняется…";
                _lblOverviewUpdated.Text = "Идёт анализ…";
                UpdateGameView();
                UpdateHistoryView();
            }
            catch { }

            BeginInvoke((Action)delegate
            {
                try
                {
                    try
                    {
                        _lastHealth = SystemHealth.GetHealthData();
                    }
                    catch (Exception ex)
                    {
                        WriteLog("Ошибка анализа: " + ex.Message, "err");
                    }
                    _lastHealthAt = DateTime.Now;
                    try { UpdateOverview(); } catch { }
                    SetPage("overview");
                    StartOverviewTimer();
                    try
                    {
                        MemoryInfo m = SystemHealth.GetMemoryInfo();
                        double? cpu0 = null;
                        if (_lastHealth != null && _lastHealth.CpuLoad.HasValue) cpu0 = _lastHealth.CpuLoad.Value;
                        if (cpu0.HasValue) _chart.AddSample(cpu0.Value, m.Pct);
                    }
                    catch { }
                    InvokeScan();
                }
                catch (Exception ex)
                {
                    WriteLog("Ошибка первичной загрузки: " + ex.Message, "err");
                }
            });
        }
    }
}
