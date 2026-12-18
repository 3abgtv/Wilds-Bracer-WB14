using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace WB14.Setup
{
    // Version hints do not grant permission to install a DLL. Only the two
    // local SHA-256 identities from tools/ref_builds.py grant that permission.
    internal static class RefBuilds
    {
        internal const string RevisionFile = "reframework_revision.txt";
        internal const string LogFile = "re2_framework_log.txt";
        internal const string Source =
            "https://github.com/praydog/REFramework-nightly/releases/tag/nightly-01473-c79beac7c6e7cc9b12c4931006fba33d731a5adf";
        const string Index = "2cb733587b5a876241b11bc0d4ee9021052862563bf0fa3d0987f018780dd2b2";
        static readonly Dictionary<string, string> Nightlies = new Dictionary<string, string>();
        internal static readonly Dictionary<string, string> Trusted = new Dictionary<string, string>();
        static RefBuilds()
        {
            foreach (string line in Encoding.ASCII.GetString(Payload.Resource("ref.txt", Index)).Split('\n'))
            {
                if (line.Length == 0) continue;
                var row = line.Split(' ');
                Guard.Require(row.Length == 3 && Regex.IsMatch(row[0], @"\A[0-9]{5}\z") &&
                                  ParseRevision(row[1]) == row[1],
                              "REFramework 版本表格式错误。");
                Nightlies.Add(row[1], row[0]);
                if (row[2] == "-") continue;
                Guard.Require(Guard.IsHash(row[2]), "REFramework 校验值格式错误。");
                Trusted.Add(row[2], row[1]);
            }
            Guard.Require(Nightlies.Count == 175 && Trusted.Count == 2, "REFramework 版本表不完整。");
        }

        internal static string ParseRevision(string text)
        {
            string token = text.TrimStart('\ufeff').Trim();
            return Regex.IsMatch(token, @"\A[0-9a-fA-F]{40}\z") ? token.ToLowerInvariant() : null;
        }

        internal static string Label(string revision)
        {
            string number;
            return Nightlies.TryGetValue(revision, out number)
                       ? "Nightly " + number + " · " + revision.Substring(0, 8)
                       : "提交 " + revision.Substring(0, 8);
        }

        internal static bool BeforeFix(string revision)
        {
            string number;
            return Nightlies.TryGetValue(revision, out number) && String.CompareOrdinal(number, "01428") < 0;
        }

        static bool Hex(byte b) { return b >= '0' && b <= '9' || b >= 'a' && b <= 'f' || b >= 'A' && b <= 'F'; }

        // A normal non-VR installation often consists of dinput8.dll alone.
        // Inspect only a revision string matching the offline public tag list.
        // No native code is loaded, and ambiguous markers never pick a version.
        internal static string Embedded(byte[] data)
        {
            string found = null;
            for (int i = 0; i < data.Length;)
            {
                if (!Hex(data[i]))
                {
                    i++;
                    continue;
                }
                int start = i++;
                while (i < data.Length && Hex(data[i]))
                    i++;
                if (i - start != 40) continue;
                string value = Encoding.ASCII.GetString(data, start, 40).ToLowerInvariant();
                if (!Nightlies.ContainsKey(value)) continue;
                if (found != null && value != found) return null;
                found = value;
            }
            return found;
        }

        internal static string LastRun(string header)
        {
            // Ignore expressions printed later by mods or by other loggers.
            foreach (string line in header.TrimStart('\ufeff').Split('\n').Take(18))
            {
                var m = Regex.Match(
                    line, @"^\[[^\]\r\n]{1,60}\] \[REFramework\] \[info\] Commit hash:\s*([0-9a-fA-F]{40})\s*$");
                if (m.Success) return m.Groups[1].Value.ToLowerInvariant();
            }
            return null;
        }

        // Never include the raw game log or the contents of a marker file in exports.
        internal static string ReadRecord(string path, bool isLog, out bool present)
        {
            present = Guard.Probe(path, false);
            if (!present) return null;
            using (var input =
                       File.Open(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                if (!isLog && input.Length > 256) return null;
                byte[] head = new byte[isLog ? 8192 : 256];
                int count = 0;
                while (count < head.Length)
                {
                    int n = input.Read(head, count, head.Length - count);
                    if (n == 0) break;
                    count += n;
                }
                string text = Encoding.UTF8.GetString(head, 0, count);
                return isLog ? LastRun(text) : ParseRevision(text);
            }
        }
    }

    internal sealed partial class Plan
    {
        internal string RefDescription;
        internal bool VersionWarning;
        private void ReadEnvironment(string stamp)
        {
            var game = Guard.Under(Context.Root, Guard.GameExe);
            try
            {
                // Read the version resource only, never start the game.
                if (Guard.Probe(game, false))
                {
                    var v = FileVersionInfo.GetVersionInfo(game);
                    if (v.FileMajorPart != 0)
                    {
                        var ver =
                            new Version(v.FileMajorPart, v.FileMinorPart, v.FileBuildPart, v.FilePrivatePart);
                        Add("环境", "Monster Hunter Wilds", ver.ToString(), Level.Info,
                            "游戏文件版本，兼容性仍需进场确认。");
                    }
                }
            }
            catch (Exception e)
            {
                Trace.Error("读取游戏版本资源", e);
            }
            foreach (var name in new[] { RefBuilds.RevisionFile, RefBuilds.LogFile })
            {
                bool isLog = name == RefBuilds.LogFile;
                string title = isLog ? "REF 上次运行" : "REF 版本文件";
                try
                {
                    bool present;
                    string revision = RefBuilds.ReadRecord(Guard.Under(Context.Root, name), isLog, out present);
                    if (!present) continue;
                    if (revision == null)
                    {
                        Add("环境", title, "无法识别", Level.Info,
                            name + " 没有有效的提交号，不作为 DLL 版本依据。");
                        continue;
                    }
                    Trace.Write(name + " 提交 " + revision);
                    bool conflict = stamp != null && revision != stamp;
                    bool old = RefBuilds.BeforeFix(revision);
                    bool warn = conflict || (stamp == null && old);
                    VersionWarning |= warn;
                    string hint = RefBuilds.Label(revision) + "。" +
                                  (conflict        ? "与磁盘 DLL 不同，可能是更新前记录。重启游戏后复查。"
                                   : stamp == null ? "仅供排查，不能据此核验当前 DLL。"
                                                   : "与磁盘标记一致。");
                    if (old) hint += " 此记录早于 #1863 的搜索路径修复。";
                    Add("环境", title,
                        conflict ? "记录不同"
                        : old    ? "早期记录"
                                 : "版本记录",
                        warn ? Level.Warning : Level.Info, hint);
                }
                catch (Exception e)
                {
                    Trace.Error("读取可选版本记录 " + name, e);
                    Add("环境", title, "无法读取", Level.Info, "保留原文件。仅按可用证据检查 DLL。");
                }
            }
        }

        private void InspectFramework(string source)
        {
            string hash = Observe(Payload.Ref, String.Join(" / ", RefBuilds.Trusted.Keys));
            string stamp;
            bool known = RefBuilds.Trusted.TryGetValue(hash, out stamp);
            bool missing = hash == Guard.Missing;
            bool other = !missing && !known && Guard.IsNative(Context.Destination(Payload.Ref), true);
            if (other)
            {
                string file = Context.Destination(Payload.Ref);
                if (new FileInfo(file).Length <= 64 * 1024 * 1024)
                {
                    var data = Guard.ReadAll(file, 64 * 1024 * 1024);
                    Guard.Require(Guard.Hash(data) == hash, "REFramework 在扫描期间变化，请重新检查。");
                    stamp = RefBuilds.Embedded(data);
                }
            }
            if (known) Dependencies++;
            bool old = stamp != null && RefBuilds.BeforeFix(stamp);
            string state = known ? "已核验" : missing ? "缺失" : old ? "版本较旧" : other ? "未核验" : "格式异常";
            string label = stamp != null ? RefBuilds.Label(stamp) : "dinput8.dll";
            string detail = known     ? "DLL 摘要匹配，含 autorun 路径修复 #1863。"
                            : missing ? "可选择已核验的本地 DLL 或 ZIP 补齐。"
                            : old     ? "标记早于 Nightly 01428，延迟加载可能找不到盾斧。备份并核对兼容的 01473。"
                                      : "仅版本标记不能确认文件。保留现有 DLL，请按原作者说明核对。";
            RefDescription = "REFramework " + label + " · " + state + "。" + detail;
            Add("前置", "REFramework · " + label, state,
                known           ? Level.Good
                : other && !old ? Level.Warning
                                : Level.Problem,
                detail);
            if (stamp != null) Trace.Write("REF 磁盘提交 " + stamp + (known ? " · 摘要核验" : " · 仅版本标记"));
            ReadEnvironment(stamp);
            if (String.IsNullOrEmpty(source)) return;
            if (missing)
            {
                byte[] data = Payload.Library(source, Payload.Ref, Trace);
                string build = RefBuilds.Label(RefBuilds.Trusted[Guard.Hash(data)]);
                Schedule(Payload.Ref, data, "补齐 REFramework " + build);
            }
            else
                Notes.Add("已有 dinput8.dll，已跳过框架替换。需要升级请先备份，再按官方说明处理。");
        }
    }
}
