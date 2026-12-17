using System;
using System.Collections;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace ClaudeRtl
{
    public sealed class AsarInspectResult
    {
        public bool Ok;
        public string Error;
        public string AsarPath;
        public long AsarSize;
        public string AsarHeaderSha256;
        public bool HasPatchMarker;
        public string MarkerJson;
        public string EmbeddedConfigJson;
        public bool IndexPreHasHookAnchor;
        public int IndexPreAnchorCount;
        public bool MainViewHasSourceMap;
        public bool QuickWindowHasSourceMap;
        public bool IndexPreAlreadyPatched;
        public bool MainViewAlreadyPatched;
        public bool QuickWindowAlreadyPatched;
        public long ExeSize;
        public bool FusesFound;
        public bool EmbeddedAsarValidationEnabled;
        public bool OnlyLoadAppFromAsarEnabled;
        public bool IntegritySlotFound;
        public string AppAsarIntegrityValue;
        public int IntegrityValueFileOffset;
        public bool IntegrityMatchesHeader;
    }

    public sealed class AsarPatchResult
    {
        public bool Ok;
        public string AsarOutPath;
        public string ExeOutPath;
        public long AsarOutBytes;
        public long ExeOutBytes;
        public string OriginalHeaderSha256;
        public string PatchedHeaderSha256;
        public long PatchedIndexPreBytes;
        public long PatchedMainViewBytes;
        public long PatchedQuickWindowBytes;
    }

    internal sealed class JsonParseException : Exception
    {
        public JsonParseException(string message) : base(message) { }
    }

    internal static class MiniJson
    {
        public static object Parse(string json)
        {
            if (json == null) throw new ArgumentNullException("json");
            int idx = 0;
            object val = ParseValue(json, ref idx);
            SkipWhitespace(json, ref idx);
            if (idx != json.Length)
            {
                throw new JsonParseException("Unexpected trailing JSON content at index " + idx.ToString(CultureInfo.InvariantCulture));
            }
            return val;
        }

        public static string Stringify(object obj)
        {
            StringBuilder sb = new StringBuilder(4096);
            WriteValue(sb, obj);
            return sb.ToString();
        }

        private static void SkipWhitespace(string s, ref int idx)
        {
            while (idx < s.Length)
            {
                char c = s[idx];
                if (c == ' ' || c == '\t' || c == '\r' || c == '\n') idx++;
                else break;
            }
        }

        private static object ParseValue(string s, ref int idx)
        {
            SkipWhitespace(s, ref idx);
            if (idx >= s.Length) throw new JsonParseException("Unexpected end of JSON");
            char c = s[idx];
            if (c == '{') return ParseObject(s, ref idx);
            if (c == '[') return ParseArray(s, ref idx);
            if (c == '"') return ParseString(s, ref idx);
            if (c == 't')
            {
                if (string.Compare(s, idx, "true", 0, 4, StringComparison.Ordinal) == 0) { idx += 4; return true; }
                throw new JsonParseException("Invalid literal at " + idx.ToString(CultureInfo.InvariantCulture));
            }
            if (c == 'f')
            {
                if (string.Compare(s, idx, "false", 0, 5, StringComparison.Ordinal) == 0) { idx += 5; return false; }
                throw new JsonParseException("Invalid literal at " + idx.ToString(CultureInfo.InvariantCulture));
            }
            if (c == 'n')
            {
                if (string.Compare(s, idx, "null", 0, 4, StringComparison.Ordinal) == 0) { idx += 4; return null; }
                throw new JsonParseException("Invalid literal at " + idx.ToString(CultureInfo.InvariantCulture));
            }
            if (c == '-' || (c >= '0' && c <= '9')) return ParseNumber(s, ref idx);
            throw new JsonParseException("Unexpected character '" + c + "' at " + idx.ToString(CultureInfo.InvariantCulture));
        }

        private static OrderedDictionary ParseObject(string s, ref int idx)
        {
            idx++; // skip '{'
            OrderedDictionary dict = new OrderedDictionary(StringComparer.Ordinal);
            SkipWhitespace(s, ref idx);
            if (idx < s.Length && s[idx] == '}') { idx++; return dict; }

            while (true)
            {
                SkipWhitespace(s, ref idx);
                if (idx >= s.Length || s[idx] != '"')
                    throw new JsonParseException("Expected object key string at " + idx.ToString(CultureInfo.InvariantCulture));
                string key = ParseString(s, ref idx);
                SkipWhitespace(s, ref idx);
                if (idx >= s.Length || s[idx] != ':')
                    throw new JsonParseException("Expected ':' after key at " + idx.ToString(CultureInfo.InvariantCulture));
                idx++;
                object val = ParseValue(s, ref idx);
                dict[key] = val;
                SkipWhitespace(s, ref idx);
                if (idx >= s.Length) throw new JsonParseException("Unterminated JSON object");
                if (s[idx] == '}') { idx++; return dict; }
                if (s[idx] != ',') throw new JsonParseException("Expected ',' or '}' at " + idx.ToString(CultureInfo.InvariantCulture));
                idx++;
            }
        }

        private static List<object> ParseArray(string s, ref int idx)
        {
            idx++; // skip '['
            List<object> list = new List<object>();
            SkipWhitespace(s, ref idx);
            if (idx < s.Length && s[idx] == ']') { idx++; return list; }

            while (true)
            {
                list.Add(ParseValue(s, ref idx));
                SkipWhitespace(s, ref idx);
                if (idx >= s.Length) throw new JsonParseException("Unterminated JSON array");
                if (s[idx] == ']') { idx++; return list; }
                if (s[idx] != ',') throw new JsonParseException("Expected ',' or ']' at " + idx.ToString(CultureInfo.InvariantCulture));
                idx++;
            }
        }

        private static string ParseString(string s, ref int idx)
        {
            idx++; // skip opening '"'
            StringBuilder sb = new StringBuilder();
            while (idx < s.Length)
            {
                char c = s[idx++];
                if (c == '"') return sb.ToString();
                if (c == '\\')
                {
                    if (idx >= s.Length) throw new JsonParseException("Unterminated escape in string");
                    char esc = s[idx++];
                    switch (esc)
                    {
                        case '"': sb.Append('"'); break;
                        case '\\': sb.Append('\\'); break;
                        case '/': sb.Append('/'); break;
                        case 'b': sb.Append('\b'); break;
                        case 'f': sb.Append('\f'); break;
                        case 'n': sb.Append('\n'); break;
                        case 'r': sb.Append('\r'); break;
                        case 't': sb.Append('\t'); break;
                        case 'u':
                            if (idx + 4 > s.Length) throw new JsonParseException("Invalid \\u escape");
                            int code = int.Parse(s.Substring(idx, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture);
                            sb.Append((char)code);
                            idx += 4;
                            break;
                        default:
                            throw new JsonParseException("Invalid escape \\" + esc);
                    }
                }
                else
                {
                    sb.Append(c);
                }
            }
            throw new JsonParseException("Unterminated JSON string");
        }

        private static object ParseNumber(string s, ref int idx)
        {
            int start = idx;
            bool isFloat = false;
            if (s[idx] == '-') idx++;
            while (idx < s.Length && s[idx] >= '0' && s[idx] <= '9') idx++;
            if (idx < s.Length && s[idx] == '.')
            {
                isFloat = true;
                idx++;
                while (idx < s.Length && s[idx] >= '0' && s[idx] <= '9') idx++;
            }
            if (idx < s.Length && (s[idx] == 'e' || s[idx] == 'E'))
            {
                isFloat = true;
                idx++;
                if (idx < s.Length && (s[idx] == '+' || s[idx] == '-')) idx++;
                while (idx < s.Length && s[idx] >= '0' && s[idx] <= '9') idx++;
            }
            string numStr = s.Substring(start, idx - start);
            if (!isFloat)
            {
                long lv;
                if (long.TryParse(numStr, NumberStyles.Integer, CultureInfo.InvariantCulture, out lv))
                    return lv;
            }
            return double.Parse(numStr, NumberStyles.Float, CultureInfo.InvariantCulture);
        }

        private static void WriteValue(StringBuilder sb, object val)
        {
            if (val == null) { sb.Append("null"); return; }
            if (val is bool) { sb.Append(((bool)val) ? "true" : "false"); return; }
            if (val is string) { WriteString(sb, (string)val); return; }
            if (val is int || val is long || val is uint || val is ulong || val is short)
            {
                sb.Append(Convert.ToString(val, CultureInfo.InvariantCulture));
                return;
            }
            if (val is double || val is float || val is decimal)
            {
                sb.Append(Convert.ToString(val, CultureInfo.InvariantCulture));
                return;
            }
            OrderedDictionary od = val as OrderedDictionary;
            if (od != null)
            {
                sb.Append('{');
                bool first = true;
                foreach (DictionaryEntry de in od)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    WriteString(sb, (string)de.Key);
                    sb.Append(':');
                    WriteValue(sb, de.Value);
                }
                sb.Append('}');
                return;
            }
            IDictionary dict = val as IDictionary;
            if (dict != null)
            {
                sb.Append('{');
                bool first = true;
                foreach (DictionaryEntry de in dict)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    WriteString(sb, Convert.ToString(de.Key, CultureInfo.InvariantCulture));
                    sb.Append(':');
                    WriteValue(sb, de.Value);
                }
                sb.Append('}');
                return;
            }
            IList list = val as IList;
            if (list != null)
            {
                sb.Append('[');
                for (int i = 0; i < list.Count; i++)
                {
                    if (i > 0) sb.Append(',');
                    WriteValue(sb, list[i]);
                }
                sb.Append(']');
                return;
            }
            throw new InvalidOperationException("Unsupported JSON value type: " + val.GetType().FullName);
        }

        private static void WriteString(StringBuilder sb, string str)
        {
            sb.Append('"');
            for (int i = 0; i < str.Length; i++)
            {
                char c = str[i];
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\b': sb.Append("\\b"); break;
                    case '\f': sb.Append("\\f"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20)
                        {
                            sb.Append("\\u");
                            sb.Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        }
                        else
                        {
                            sb.Append(c);
                        }
                        break;
                }
            }
            sb.Append('"');
        }
    }

    public static class AsarEngine
    {
        private const int IntegrityBlockSize = 4194304; // 4 MiB
        private const string MarkerRelPath = ".vite/build/claude-rtl-marker.json";
        private const string ConfigRelPath = ".vite/build/claude-rtl/config.json";
        private static readonly byte[] SentinelElectron45 = Encoding.ASCII.GetBytes("dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX");
        private static readonly byte[] SentinelStandard = Encoding.ASCII.GetBytes("dL7pKGdnNz796PjyjQUSICCH4QbMM9aQ");

        private sealed class AsarHeaderInfo
        {
            public OrderedDictionary Root;
            public byte[] JsonBytes;
            public string HeaderSha256;
            public long DataOffset;
        }

        private sealed class CopyChunk
        {
            public bool IsBuffer;
            public byte[] Buffer;
            public long SrcOffset;
            public long Size;
        }

        private static string Sha256Hex(byte[] data, int offset, int count)
        {
            using (SHA256 sha = SHA256.Create())
            {
                byte[] hash = sha.ComputeHash(data, offset, count);
                StringBuilder sb = new StringBuilder(64);
                for (int i = 0; i < hash.Length; i++)
                {
                    sb.Append(hash[i].ToString("x2", CultureInfo.InvariantCulture));
                }
                return sb.ToString();
            }
        }

        private static string Sha256Hex(byte[] data)
        {
            return Sha256Hex(data, 0, data.Length);
        }

        private static uint ReadUInt32LE(byte[] buf, int off)
        {
            return (uint)(buf[off] | (buf[off + 1] << 8) | (buf[off + 2] << 16) | (buf[off + 3] << 24));
        }

        private static void WriteUInt32LE(byte[] buf, int off, uint val)
        {
            buf[off] = (byte)(val & 0xFF);
            buf[off + 1] = (byte)((val >> 8) & 0xFF);
            buf[off + 2] = (byte)((val >> 16) & 0xFF);
            buf[off + 3] = (byte)((val >> 24) & 0xFF);
        }

        private static int IndexOfBytes(byte[] haystack, byte[] needle, int startIndex)
        {
            if (needle.Length == 0 || startIndex + needle.Length > haystack.Length) return -1;
            byte first = needle[0];
            int max = haystack.Length - needle.Length;
            for (int i = startIndex; i <= max; i++)
            {
                if (haystack[i] != first) continue;
                bool match = true;
                for (int j = 1; j < needle.Length; j++)
                {
                    if (haystack[i + j] != needle[j]) { match = false; break; }
                }
                if (match) return i;
            }
            return -1;
        }

        private static AsarHeaderInfo ReadAsarHeader(string asarPath)
        {
            using (FileStream fs = new FileStream(asarPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                byte[] hdr = new byte[16];
                if (fs.Read(hdr, 0, 16) != 16) throw new InvalidDataException("Invalid ASAR header (< 16 bytes)");
                uint magic = ReadUInt32LE(hdr, 0);
                uint pickleSize = ReadUInt32LE(hdr, 4);
                uint jsonSize = ReadUInt32LE(hdr, 12);
                if (magic != 4 || jsonSize == 0 || jsonSize > 64 * 1024 * 1024)
                {
                    throw new InvalidDataException(string.Format(CultureInfo.InvariantCulture, "Unexpected ASAR header values: magic={0}, jsonSize={1}", magic, jsonSize));
                }

                byte[] jsonBytes = new byte[jsonSize];
                int readTotal = 0;
                while (readTotal < (int)jsonSize)
                {
                    int n = fs.Read(jsonBytes, readTotal, (int)jsonSize - readTotal);
                    if (n <= 0) throw new InvalidDataException("Truncated ASAR JSON header");
                    readTotal += n;
                }

                string jsonStr = Encoding.UTF8.GetString(jsonBytes);
                OrderedDictionary root = MiniJson.Parse(jsonStr) as OrderedDictionary;
                if (root == null) throw new InvalidDataException("ASAR header root is not a JSON object");

                AsarHeaderInfo info = new AsarHeaderInfo();
                info.Root = root;
                info.JsonBytes = jsonBytes;
                info.HeaderSha256 = Sha256Hex(jsonBytes);
                info.DataOffset = 8L + (long)pickleSize;
                return info;
            }
        }

        private static OrderedDictionary GetAsarNode(OrderedDictionary root, string relPath)
        {
            string[] parts = relPath.Split(new char[] { '/' }, StringSplitOptions.RemoveEmptyEntries);
            OrderedDictionary cur = root;
            for (int i = 0; i < parts.Length; i++)
            {
                if (cur == null || !cur.Contains("files")) return null;
                OrderedDictionary files = cur["files"] as OrderedDictionary;
                if (files == null || !files.Contains(parts[i])) return null;
                cur = files[parts[i]] as OrderedDictionary;
            }
            return cur;
        }

        private static void SetAsarFileNode(OrderedDictionary root, string relPath, OrderedDictionary meta)
        {
            string[] parts = relPath.Split(new char[] { '/' }, StringSplitOptions.RemoveEmptyEntries);
            OrderedDictionary cur = root;
            for (int i = 0; i < parts.Length - 1; i++)
            {
                string dir = parts[i];
                if (!cur.Contains("files")) cur["files"] = new OrderedDictionary(StringComparer.Ordinal);
                OrderedDictionary files = (OrderedDictionary)cur["files"];
                if (!files.Contains(dir))
                {
                    OrderedDictionary newDir = new OrderedDictionary(StringComparer.Ordinal);
                    newDir["files"] = new OrderedDictionary(StringComparer.Ordinal);
                    files[dir] = newDir;
                }
                cur = (OrderedDictionary)files[dir];
            }
            if (!cur.Contains("files")) cur["files"] = new OrderedDictionary(StringComparer.Ordinal);
            ((OrderedDictionary)cur["files"])[parts[parts.Length - 1]] = meta;
        }

        private static byte[] ReadAsarEntryBytes(string asarPath, OrderedDictionary entry, long dataOffset)
        {
            if (entry.Contains("unpacked") && Convert.ToBoolean(entry["unpacked"], CultureInfo.InvariantCulture))
            {
                throw new InvalidOperationException("Cannot read unpacked entry from ASAR body");
            }
            long size = Convert.ToInt64(entry["size"], CultureInfo.InvariantCulture);
            long offset = Convert.ToInt64(entry["offset"], CultureInfo.InvariantCulture);
            byte[] buf = new byte[size];
            if (size == 0) return buf;

            using (FileStream fs = new FileStream(asarPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                fs.Seek(dataOffset + offset, SeekOrigin.Begin);
                int readTotal = 0;
                while (readTotal < (int)size)
                {
                    int n = fs.Read(buf, readTotal, (int)size - readTotal);
                    if (n <= 0) throw new EndOfStreamException("Short read in ASAR entry");
                    readTotal += n;
                }
            }
            return buf;
        }

        private static OrderedDictionary ComputeFileIntegrity(byte[] buf)
        {
            string fullHash = Sha256Hex(buf);
            List<object> blocks = new List<object>();
            if (buf.Length == 0)
            {
                blocks.Add(fullHash);
            }
            else
            {
                for (int off = 0; off < buf.Length; off += IntegrityBlockSize)
                {
                    int len = Math.Min(IntegrityBlockSize, buf.Length - off);
                    blocks.Add(Sha256Hex(buf, off, len));
                }
            }
            OrderedDictionary integ = new OrderedDictionary(StringComparer.Ordinal);
            integ["algorithm"] = "SHA256";
            integ["hash"] = fullHash;
            integ["blockSize"] = (long)IntegrityBlockSize;
            integ["blocks"] = blocks;
            return integ;
        }

        private static void InspectExeInternal(byte[] exeBytes, AsarInspectResult res)
        {
            res.ExeSize = exeBytes.Length;

            int fuseIdx = IndexOfBytes(exeBytes, SentinelElectron45, 0);
            int sentinelLen = SentinelElectron45.Length;
            if (fuseIdx == -1)
            {
                fuseIdx = IndexOfBytes(exeBytes, SentinelStandard, 0);
                sentinelLen = SentinelStandard.Length;
            }

            if (fuseIdx != -1 && fuseIdx + sentinelLen + 2 < exeBytes.Length)
            {
                int count = exeBytes[fuseIdx + sentinelLen + 1];
                if (fuseIdx + sentinelLen + 2 + count <= exeBytes.Length)
                {
                    res.FusesFound = true;
                    if (count > 4) res.EmbeddedAsarValidationEnabled = (exeBytes[fuseIdx + sentinelLen + 2 + 4] == (byte)'1');
                    if (count > 5) res.OnlyLoadAppFromAsarEnabled = (exeBytes[fuseIdx + sentinelLen + 2 + 5] == (byte)'1');
                }
            }

            byte[] marker = Encoding.ASCII.GetBytes("[{\"file\":\"resources\\\\app.asar\"");
            int slotIdx = IndexOfBytes(exeBytes, marker, 0);
            if (slotIdx == -1)
            {
                marker = Encoding.ASCII.GetBytes("[{\"file\":\"resources/app.asar\"");
                slotIdx = IndexOfBytes(exeBytes, marker, 0);
            }

            if (slotIdx != -1)
            {
                byte[] endBracket = new byte[] { (byte)']' };
                int endJson = IndexOfBytes(exeBytes, endBracket, slotIdx);
                if (endJson != -1 && endJson - slotIdx < 2048)
                {
                    string jsonStr = Encoding.UTF8.GetString(exeBytes, slotIdx, endJson - slotIdx + 1);
                    List<object> entries = MiniJson.Parse(jsonStr) as List<object>;
                    if (entries != null)
                    {
                        for (int i = 0; i < entries.Count; i++)
                        {
                            OrderedDictionary item = entries[i] as OrderedDictionary;
                            if (item == null || !item.Contains("file") || !item.Contains("value")) continue;
                            string fileName = Convert.ToString(item["file"], CultureInfo.InvariantCulture);
                            if (fileName == "resources\\app.asar" || fileName == "resources/app.asar")
                            {
                                string val = Convert.ToString(item["value"], CultureInfo.InvariantCulture);
                                byte[] valSearch = Encoding.ASCII.GetBytes("\"value\":\"" + val + "\"");
                                int valPos = IndexOfBytes(exeBytes, valSearch, slotIdx);
                                if (valPos != -1 && valPos < endJson)
                                {
                                    res.IntegritySlotFound = true;
                                    res.AppAsarIntegrityValue = val;
                                    res.IntegrityValueFileOffset = valPos + "\"value\":\"".Length;
                                }
                                break;
                            }
                        }
                    }
                }
            }
        }

        public static AsarInspectResult Inspect(string asarPath, string exePath)
        {
            AsarInspectResult res = new AsarInspectResult();
            res.AsarPath = asarPath;
            try
            {
                AsarHeaderInfo asar = ReadAsarHeader(asarPath);
                res.AsarSize = new FileInfo(asarPath).Length;
                res.AsarHeaderSha256 = asar.HeaderSha256;

                OrderedDictionary markerNode = GetAsarNode(asar.Root, MarkerRelPath);
                if (markerNode != null && !(markerNode.Contains("unpacked") && Convert.ToBoolean(markerNode["unpacked"], CultureInfo.InvariantCulture)))
                {
                    res.HasPatchMarker = true;
                    res.MarkerJson = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarPath, markerNode, asar.DataOffset));
                }

                OrderedDictionary cfgNode = GetAsarNode(asar.Root, ConfigRelPath);
                if (cfgNode != null && !(cfgNode.Contains("unpacked") && Convert.ToBoolean(cfgNode["unpacked"], CultureInfo.InvariantCulture)))
                {
                    res.EmbeddedConfigJson = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarPath, cfgNode, asar.DataOffset));
                }

                OrderedDictionary idxNode = GetAsarNode(asar.Root, ".vite/build/index.pre.js");
                if (idxNode != null)
                {
                    string s = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarPath, idxNode, asar.DataOffset));
                    bool looksValidMain = s.Length > 0 && (s.Contains("electron") || s.Contains("ipcMain") || s.Contains("//# sourceMappingURL="));
                    res.IndexPreHasHookAnchor = looksValidMain;
                    res.IndexPreAnchorCount = looksValidMain ? 1 : 0;
                    res.IndexPreAlreadyPatched = s.Contains("CLAUDE_RTL_MAIN_START");
                }

                OrderedDictionary mvNode = GetAsarNode(asar.Root, ".vite/build/mainView.js");
                if (mvNode != null)
                {
                    string s = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarPath, mvNode, asar.DataOffset));
                    res.MainViewHasSourceMap = s.Contains("//# sourceMappingURL=");
                    res.MainViewAlreadyPatched = s.Contains("CLAUDE_RTL_MAINVIEW_START");
                }

                OrderedDictionary qwNode = GetAsarNode(asar.Root, ".vite/build/quickWindow.js");
                if (qwNode != null)
                {
                    string s = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarPath, qwNode, asar.DataOffset));
                    res.QuickWindowHasSourceMap = s.Contains("//# sourceMappingURL=");
                    res.QuickWindowAlreadyPatched = s.Contains("CLAUDE_RTL_QUICKWIN_START");
                }

                byte[] exeBytes = File.ReadAllBytes(exePath);
                InspectExeInternal(exeBytes, res);
                res.IntegrityMatchesHeader = res.IntegritySlotFound && string.Equals(res.AppAsarIntegrityValue, res.AsarHeaderSha256, StringComparison.OrdinalIgnoreCase);
                res.Ok = true;
            }
            catch (Exception ex)
            {
                res.Ok = false;
                res.Error = ex.Message;
            }
            return res;
        }

        private static int CountOccurrences(string text, string pattern)
        {
            int count = 0;
            int idx = 0;
            while ((idx = text.IndexOf(pattern, idx, StringComparison.Ordinal)) != -1)
            {
                count++;
                idx += pattern.Length;
            }
            return count;
        }

        public static byte[] StripPeAuthenticodeSignatureBytes(byte[] exeBytes)
        {
            byte[] outBytes = new byte[exeBytes.Length];
            Buffer.BlockCopy(exeBytes, 0, outBytes, 0, exeBytes.Length);
            if (outBytes.Length < 0x40) throw new InvalidDataException("PE file too small");

            int peOff = BitConverter.ToInt32(outBytes, 0x3C);
            if (peOff <= 0 || peOff + 24 > outBytes.Length) throw new InvalidDataException("Invalid PE header offset");
            if (outBytes[peOff] != (byte)'P' || outBytes[peOff + 1] != (byte)'E' || outBytes[peOff + 2] != 0 || outBytes[peOff + 3] != 0)
            {
                throw new InvalidDataException("Invalid PE signature");
            }

            ushort magic = BitConverter.ToUInt16(outBytes, peOff + 24);
            int certEntryOff = peOff + 24 + (magic == 0x20B ? 144 : 128);
            if (certEntryOff + 8 > outBytes.Length) throw new InvalidDataException("Invalid PE certificate directory offset");

            uint certOffset = ReadUInt32LE(outBytes, certEntryOff);
            uint certSize = ReadUInt32LE(outBytes, certEntryOff + 4);
            if (certOffset > 0 && certSize > 0 && (long)certOffset + (long)certSize == (long)outBytes.Length)
            {
                WriteUInt32LE(outBytes, certEntryOff, 0);
                WriteUInt32LE(outBytes, certEntryOff + 4, 0);
                byte[] trimmed = new byte[certOffset];
                Buffer.BlockCopy(outBytes, 0, trimmed, 0, (int)certOffset);
                return trimmed;
            }
            return outBytes;
        }

        public static void StripPeAuthenticodeFile(string inPath, string outPath)
        {
            byte[] raw = File.ReadAllBytes(inPath);
            byte[] stripped = StripPeAuthenticodeSignatureBytes(raw);
            File.WriteAllBytes(outPath, stripped);
        }

        private static string BuildInjectedIndexPre(string orig)
        {
            if (string.IsNullOrEmpty(orig))
            {
                throw new InvalidDataException(".vite/build/index.pre.js is empty.");
            }
            if (orig.Contains("CLAUDE_RTL_MAIN_START"))
            {
                return orig;
            }
            string snippet =
                "/* === CLAUDE_RTL_MAIN_START === */\n" +
                ";(function(){try{if(!globalThis.__claudeRtlIpcRegistered&&typeof require===\"function\"){globalThis.__claudeRtlIpcRegistered=!0;const e=require(\"electron\"),t=require(\"node:path\"),r=require(\"node:fs\");if(e&&e.ipcMain){let n=null;e.ipcMain.handle(\"__claude_rtl_get_payload__\",()=>{if(n)return n;const d=t.join(__dirname,\"claude-rtl\");let o={};try{o=JSON.parse(r.readFileSync(t.join(d,\"config.json\"),\"utf8\"))}catch{}let m=[];try{m=JSON.parse(r.readFileSync(t.join(d,\"fonts.json\"),\"utf8\"))}catch{}const f=[];if(Array.isArray(m)&&m.length>0){for(const it of m){try{const b=r.readFileSync(t.join(d,\"fonts\",it.file));f.push({bytes:Uint8Array.from(b),role:String(it.role||\"prose\"),weight:String(it.weight||\"400\"),style:String(it.style||\"normal\")})}catch{}}}else{try{const b=r.readFileSync(t.join(d,\"persian-font.bin\"));f.push({bytes:Uint8Array.from(b),role:\"prose\",weight:\"100 900\",style:\"normal\"})}catch{}}return n={css:r.readFileSync(t.join(d,\"claude-rtl.css\"),\"utf8\"),fonts:f,config:o},n})}}}catch{}})();\n" +
                "/* === CLAUDE_RTL_MAIN_END === */\n";

            return InjectBeforeSourceMap(orig, snippet, "//# sourceMappingURL=");
        }

        private static string BuildPreloadLoaderBlock(string startTag, string endTag, string engineCode, bool checkOrigin)
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine(startTag);
            sb.AppendLine(";(function(){");
            sb.AppendLine("  if(globalThis.__claudeRtlPreloadInit)return;");
            sb.AppendLine("  globalThis.__claudeRtlPreloadInit=!0;");
            sb.AppendLine("  const e=require(\"electron\");");
            if (checkOrigin)
            {
                sb.AppendLine("  function isTargetOrigin(){");
                sb.AppendLine("    try{");
                sb.AppendLine("      const href=window.location.href||\"\",org=window.location.origin||\"\";");
                sb.AppendLine("      if(org===\"app://localhost\"||org===\"claude-ui://bundle\")return!0;");
                sb.AppendLine("      const u=new URL(href);");
                sb.AppendLine("      return u.hostname===\"claude.ai\"||u.hostname.endsWith(\".claude.ai\")||u.hostname===\"claude.com\"||u.hostname.endsWith(\".claude.com\");");
                sb.AppendLine("    }catch{return!1}");
                sb.AppendLine("  }");
                sb.AppendLine("  if(!isTargetOrigin())return;");
            }
            sb.AppendLine("  function applyCssVars(cfg){");
            sb.AppendLine("    const root=document.documentElement;");
            sb.AppendLine("    if(!root)return;");
            sb.AppendLine("    const scale=(cfg&&typeof cfg.fontScale===\"number\"?cfg.fontScale:100)/100;");
            sb.AppendLine("    const weight=(cfg&&typeof cfg.fontWeight===\"number\"?cfg.fontWeight:400);");
            sb.AppendLine("    const lh=(cfg&&typeof cfg.lineHeight===\"number\"?cfg.lineHeight:1.7);");
            sb.AppendLine("    const fn=(cfg&&cfg.fontName)?String(cfg.fontName):\"Vazirmatn\";");
            sb.AppendLine("    const codeStack=(cfg&&cfg.codeFontCssStack)?String(cfg.codeFontCssStack):\"\\\"JetBrains Mono\\\", \\\"ClaudeRTL-CodeFa\\\", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace\";");
            sb.AppendLine("    const codeScale=(cfg&&typeof cfg.codeFontScale===\"number\"?cfg.codeFontScale:100)/100;");
            sb.AppendLine("    const codeLig=(cfg&&cfg.codeLigatures===false)?!1:!0;");
            sb.AppendLine("    root.style.setProperty(\"--claude-rtl-font-name\",\"\\\"\"+fn.replace(/\"/g,\"\")+\"\\\"\");");
            sb.AppendLine("    root.style.setProperty(\"--claude-rtl-font-scale\",String(scale));");
            sb.AppendLine("    root.style.setProperty(\"--claude-rtl-font-weight\",String(weight));");
            sb.AppendLine("    root.style.setProperty(\"--claude-rtl-line-height\",String(lh));");
            sb.AppendLine("    root.style.setProperty(\"--claude-rtl-code-font-stack\",codeStack);");
            sb.AppendLine("    root.style.setProperty(\"--claude-rtl-code-scale\",String(codeScale));");
            sb.AppendLine("    if(Math.abs(scale-1)>0.005)root.classList.add(\"claude-rtl-custom-scale\");else root.classList.remove(\"claude-rtl-custom-scale\");");
            sb.AppendLine("    if(weight!==400)root.classList.add(\"claude-rtl-custom-weight\");else root.classList.remove(\"claude-rtl-custom-weight\");");
            sb.AppendLine("    if(Math.abs(codeScale-1)>0.005)root.classList.add(\"claude-rtl-custom-code-scale\");else root.classList.remove(\"claude-rtl-custom-code-scale\");");
            sb.AppendLine("    if(codeLig)root.classList.add(\"claude-rtl-code-ligatures\");else root.classList.remove(\"claude-rtl-code-ligatures\");");
            sb.AppendLine("    root.classList.add(\"claude-rtl-font-ready\");");
            sb.AppendLine("  }");
            sb.AppendLine("  e.ipcRenderer.invoke(\"__claude_rtl_get_payload__\").then(function(payload){");
            sb.AppendLine("    if(!payload||!payload.css)return;");
            sb.AppendLine("    const cfg=payload.config||{};");
            sb.AppendLine("    const fontList=Array.isArray(payload.fonts)&&payload.fonts.length?payload.fonts:(payload.fontBytes?[{bytes:payload.fontBytes,role:\"prose\",weight:\"100 900\",style:\"normal\"}]:[]);");
            sb.AppendLine("    if(!fontList.length)return;");
            sb.AppendLine("    try{e.webFrame.insertCSS(payload.css,{cssOrigin:\"author\"})}catch{}");
            sb.AppendLine("    try{");
            sb.AppendLine("      const range=\"U+0600-06FF, U+0750-077F, U+FB50-FDFF, U+FE70-FEFF, U+200C-200D\";");
            sb.AppendLine("      const fontName=(cfg&&cfg.fontName)?String(cfg.fontName):\"Vazirmatn\";");
            sb.AppendLine("      const codeFontName=(cfg&&cfg.codeFontName)?String(cfg.codeFontName):\"JetBrains Mono\";");
            sb.AppendLine("      const loads=[];");
            sb.AppendLine("      for(let i=0;i<fontList.length;i++){");
            sb.AppendLine("        const entry=fontList[i];if(!entry||!entry.bytes)continue;");
            sb.AppendLine("        const bytes=entry.bytes instanceof Uint8Array?entry.bytes:new Uint8Array(entry.bytes);");
            sb.AppendLine("        const role=String(entry.role||\"prose\");");
            sb.AppendLine("        const style=String(entry.style||\"normal\");");
            sb.AppendLine("        const wt=String(entry.weight||\"400\");");
            sb.AppendLine("        if(role===\"code\"){");
            sb.AppendLine("          if(codeFontName)loads.push(new FontFace(codeFontName,bytes,{style:style,weight:wt}).load());");
            sb.AppendLine("        }else{");
            sb.AppendLine("          const desc={style:style,weight:wt,unicodeRange:range};");
            sb.AppendLine("          loads.push(new FontFace(fontName,bytes,desc).load());");
            sb.AppendLine("          loads.push(new FontFace(\"Anthropic Arabic Fallback\",bytes,desc).load());");
            sb.AppendLine("          try{loads.push(new FontFace(\"ClaudeRTL-CodeFa\",bytes,{style:style,weight:wt,unicodeRange:range,sizeAdjust:\"94%\"}).load());}catch{loads.push(new FontFace(\"ClaudeRTL-CodeFa\",bytes,desc).load());}");
            sb.AppendLine("        }");
            sb.AppendLine("      }");
            sb.AppendLine("      Promise.allSettled(loads).then(function(results){");
            sb.AppendLine("        let added=0;");
            sb.AppendLine("        for(let j=0;j<results.length;j++){if(results[j].status===\"fulfilled\"&&results[j].value){document.fonts.add(results[j].value);added++;}}");
            sb.AppendLine("        if(added>0){var mark=function(){applyCssVars(cfg);};if(document.documentElement)mark();else document.addEventListener(\"DOMContentLoaded\",mark,{once:!0});}");
            sb.AppendLine("      }).catch(function(){});");
            sb.AppendLine("    }catch{}");
            sb.AppendLine("    if(cfg.enableRtl!==false){");
            sb.AppendLine(engineCode);
            sb.AppendLine("    }");
            sb.AppendLine("  }).catch(function(){});");
            sb.AppendLine("})();");
            sb.AppendLine(endTag);
            return sb.ToString();
        }

        private static string InjectBeforeSourceMap(string orig, string block, string sourceMapLine)
        {
            int splitIdx = -1;
            int lineLf = orig.LastIndexOf("\n//# sourceMappingURL=", StringComparison.Ordinal);
            if (lineLf != -1)
            {
                splitIdx = lineLf + 1;
            }
            else if (orig.StartsWith("//# sourceMappingURL=", StringComparison.Ordinal))
            {
                splitIdx = 0;
            }
            else if (!string.IsNullOrEmpty(sourceMapLine))
            {
                int exactIdx = orig.LastIndexOf(sourceMapLine, StringComparison.Ordinal);
                if (exactIdx != -1) splitIdx = exactIdx;
            }

            if (splitIdx != -1)
            {
                string head = orig.Substring(0, splitIdx);
                string tail = orig.Substring(splitIdx);
                string prefixSep = (head.Length > 0 && !head.EndsWith("\n", StringComparison.Ordinal)) ? "\n;\n" : "";
                return head + prefixSep + block + tail;
            }

            string eofSep = (orig.Length > 0 && !orig.EndsWith("\n", StringComparison.Ordinal)) ? "\n;\n" : "";
            return orig + eofSep + block;
        }

        private static void WalkAndBuild(
            OrderedDictionary newNode,
            OrderedDictionary origNode,
            string prefix,
            Dictionary<string, byte[]> replacements,
            List<CopyChunk> chunks,
            FileStream inStream,
            long srcDataOffset,
            ref long currentOffset)
        {
            if (!newNode.Contains("files")) return;
            OrderedDictionary files = newNode["files"] as OrderedDictionary;
            OrderedDictionary origFiles = (origNode != null && origNode.Contains("files")) ? origNode["files"] as OrderedDictionary : null;
            if (files == null) return;

            List<string> keys = new List<string>();
            foreach (DictionaryEntry de in files) keys.Add((string)de.Key);

            for (int i = 0; i < keys.Count; i++)
            {
                string name = keys[i];
                OrderedDictionary entry = files[name] as OrderedDictionary;
                OrderedDictionary origEntry = (origFiles != null && origFiles.Contains(name)) ? origFiles[name] as OrderedDictionary : null;
                if (entry == null) continue;
                string relPath = prefix.Length > 0 ? (prefix + "/" + name) : name;

                if (entry.Contains("files"))
                {
                    WalkAndBuild(entry, origEntry, relPath, replacements, chunks, inStream, srcDataOffset, ref currentOffset);
                }
                else if (entry.Contains("link"))
                {
                    // Symlink entry; no bytes
                }
                else if (entry.Contains("unpacked") && Convert.ToBoolean(entry["unpacked"], CultureInfo.InvariantCulture))
                {
                    // Stays unpacked in app.asar.unpacked
                }
                else if (replacements.ContainsKey(relPath))
                {
                    byte[] buf = replacements[relPath];
                    entry["size"] = (long)buf.Length;
                    entry["offset"] = currentOffset.ToString(CultureInfo.InvariantCulture);
                    entry["integrity"] = ComputeFileIntegrity(buf);
                    CopyChunk cc = new CopyChunk();
                    cc.IsBuffer = true;
                    cc.Buffer = buf;
                    cc.Size = buf.Length;
                    chunks.Add(cc);
                    currentOffset += buf.Length;
                }
                else
                {
                    if (origEntry == null) throw new InvalidDataException("Missing original entry for " + relPath);
                    long origSize = Convert.ToInt64(origEntry["size"], CultureInfo.InvariantCulture);
                    long origOffset = Convert.ToInt64(origEntry["offset"], CultureInfo.InvariantCulture);
                    entry["size"] = origSize;
                    entry["offset"] = currentOffset.ToString(CultureInfo.InvariantCulture);

                    if (origEntry.Contains("integrity"))
                    {
                        entry["integrity"] = origEntry["integrity"];
                    }
                    else
                    {
                        byte[] tmp = new byte[origSize];
                        if (origSize > 0)
                        {
                            inStream.Seek(srcDataOffset + origOffset, SeekOrigin.Begin);
                            int rt = 0;
                            while (rt < (int)origSize)
                            {
                                int n = inStream.Read(tmp, rt, (int)origSize - rt);
                                if (n <= 0) throw new EndOfStreamException("Short read on " + relPath);
                                rt += n;
                            }
                        }
                        entry["integrity"] = ComputeFileIntegrity(tmp);
                    }

                    CopyChunk cc = new CopyChunk();
                    cc.IsBuffer = false;
                    cc.SrcOffset = srcDataOffset + origOffset;
                    cc.Size = origSize;
                    chunks.Add(cc);
                    currentOffset += origSize;
                }
            }
        }

        public static AsarPatchResult PatchAsarAndExe(
            string asarInPath,
            string asarOutPath,
            string exeInPath,
            string exeOutPath,
            string cssPath,
            string enginePath,
            string fontPath,
            string configJson,
            string packageVersion,
            bool applyQuickEntry)
        {
            return PatchAsarAndExe(
                asarInPath,
                asarOutPath,
                exeInPath,
                exeOutPath,
                cssPath,
                enginePath,
                new string[] { fontPath },
                new string[] { "100 900" },
                configJson,
                packageVersion,
                applyQuickEntry);
        }

        public static AsarPatchResult PatchAsarAndExe(
            string asarInPath,
            string asarOutPath,
            string exeInPath,
            string exeOutPath,
            string cssPath,
            string enginePath,
            string[] fontPaths,
            string[] fontWeights,
            string configJson,
            string packageVersion,
            bool applyQuickEntry)
        {
            return PatchAsarAndExe(
                asarInPath,
                asarOutPath,
                exeInPath,
                exeOutPath,
                cssPath,
                enginePath,
                fontPaths,
                fontWeights,
                new string[0],
                new string[0],
                configJson,
                packageVersion,
                applyQuickEntry);
        }

        public static AsarPatchResult PatchAsarAndExe(
            string asarInPath,
            string asarOutPath,
            string exeInPath,
            string exeOutPath,
            string cssPath,
            string enginePath,
            string[] fontPaths,
            string[] fontWeights,
            string[] codeFontPaths,
            string[] codeFontWeights,
            string configJson,
            string packageVersion,
            bool applyQuickEntry)
        {
            if (fontPaths == null || fontPaths.Length == 0)
            {
                throw new ArgumentException("At least one font file must be provided.", "fontPaths");
            }
            if (fontWeights == null || fontWeights.Length != fontPaths.Length)
            {
                throw new ArgumentException("fontWeights length must match fontPaths length.", "fontWeights");
            }
            if (codeFontPaths == null) codeFontPaths = new string[0];
            if (codeFontWeights == null) codeFontWeights = new string[0];
            if (codeFontWeights.Length != codeFontPaths.Length)
            {
                throw new ArgumentException("codeFontWeights length must match codeFontPaths length.", "codeFontWeights");
            }

            AsarHeaderInfo srcAsar = ReadAsarHeader(asarInPath);
            if (GetAsarNode(srcAsar.Root, MarkerRelPath) != null)
            {
                throw new InvalidOperationException("Input app.asar already contains patch marker; refusing to patch a patched archive.");
            }

            AsarInspectResult exeInsp = new AsarInspectResult();
            byte[] origExeBytes = File.ReadAllBytes(exeInPath);
            InspectExeInternal(origExeBytes, exeInsp);

            if (exeInsp.EmbeddedAsarValidationEnabled && !exeInsp.IntegritySlotFound)
            {
                throw new InvalidOperationException("Embedded ASAR validation is enabled in claude.exe, but ELECTRONICSAR integrity slot was not found.");
            }
            if (exeInsp.IntegritySlotFound && !string.Equals(exeInsp.AppAsarIntegrityValue, srcAsar.HeaderSha256, StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidOperationException("Input claude.exe integrity (" + exeInsp.AppAsarIntegrityValue + ") does not match input app.asar header (" + srcAsar.HeaderSha256 + ").");
            }

            OrderedDictionary idxNode = GetAsarNode(srcAsar.Root, ".vite/build/index.pre.js");
            OrderedDictionary mvNode = GetAsarNode(srcAsar.Root, ".vite/build/mainView.js");
            if (idxNode == null || mvNode == null)
            {
                throw new InvalidDataException("Missing .vite/build/index.pre.js or .vite/build/mainView.js in app.asar");
            }

            string origIdx = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarInPath, idxNode, srcAsar.DataOffset));
            string origMv = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarInPath, mvNode, srcAsar.DataOffset));
            string cssText = File.ReadAllText(cssPath, Encoding.UTF8);
            string engineText = File.ReadAllText(enginePath, Encoding.UTF8);
            byte[] cssBytes = Encoding.UTF8.GetBytes(cssText);
            byte[] engineBytes = Encoding.UTF8.GetBytes(engineText);
            byte[] cfgBytes = Encoding.UTF8.GetBytes(configJson);

            byte[] patchedIdxBytes = Encoding.UTF8.GetBytes(BuildInjectedIndexPre(origIdx));
            string mvBlock = BuildPreloadLoaderBlock("/* === CLAUDE_RTL_MAINVIEW_START === */", "/* === CLAUDE_RTL_MAINVIEW_END === */", engineText, true);
            byte[] patchedMvBytes = Encoding.UTF8.GetBytes(InjectBeforeSourceMap(origMv, mvBlock, "//# sourceMappingURL=mainView.js.map"));

            Dictionary<string, byte[]> replacements = new Dictionary<string, byte[]>(StringComparer.Ordinal);
            replacements[".vite/build/index.pre.js"] = patchedIdxBytes;
            replacements[".vite/build/mainView.js"] = patchedMvBytes;
            replacements[".vite/build/claude-rtl/claude-rtl.css"] = cssBytes;
            replacements[".vite/build/claude-rtl/claude-rtl-engine.js"] = engineBytes;
            replacements[ConfigRelPath] = cfgBytes;

            List<object> fontManifest = new List<object>();
            HashSet<string> usedNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            StringBuilder combinedHashes = new StringBuilder();
            for (int i = 0; i < fontPaths.Length; i++)
            {
                byte[] fBytes = File.ReadAllBytes(fontPaths[i]);
                string baseName = Path.GetFileName(fontPaths[i]);
                if (string.IsNullOrEmpty(baseName)) baseName = "font-" + i.ToString(CultureInfo.InvariantCulture) + ".bin";
                string safeName = baseName;
                if (!usedNames.Add(safeName))
                {
                    safeName = i.ToString(CultureInfo.InvariantCulture) + "_" + baseName;
                    usedNames.Add(safeName);
                }
                string fHash = Sha256Hex(fBytes);
                if (combinedHashes.Length > 0) combinedHashes.Append(':');
                combinedHashes.Append(fHash);

                replacements[".vite/build/claude-rtl/fonts/" + safeName] = fBytes;
                OrderedDictionary fEntry = new OrderedDictionary(StringComparer.Ordinal);
                fEntry["file"] = safeName;
                fEntry["role"] = "prose";
                fEntry["weight"] = string.IsNullOrEmpty(fontWeights[i]) ? "400" : fontWeights[i];
                fEntry["style"] = "normal";
                fEntry["sha256"] = fHash;
                fontManifest.Add(fEntry);
            }
            for (int c = 0; c < codeFontPaths.Length; c++)
            {
                byte[] cBytes = File.ReadAllBytes(codeFontPaths[c]);
                string baseName = Path.GetFileName(codeFontPaths[c]);
                if (string.IsNullOrEmpty(baseName)) baseName = "code-font-" + c.ToString(CultureInfo.InvariantCulture) + ".bin";
                string safeName = baseName;
                if (!usedNames.Add(safeName))
                {
                    safeName = "code_" + c.ToString(CultureInfo.InvariantCulture) + "_" + baseName;
                    usedNames.Add(safeName);
                }
                string cHash = Sha256Hex(cBytes);
                if (combinedHashes.Length > 0) combinedHashes.Append(':');
                combinedHashes.Append(cHash);

                replacements[".vite/build/claude-rtl/fonts/" + safeName] = cBytes;
                OrderedDictionary cEntry = new OrderedDictionary(StringComparer.Ordinal);
                cEntry["file"] = safeName;
                cEntry["role"] = "code";
                cEntry["weight"] = string.IsNullOrEmpty(codeFontWeights[c]) ? "100 800" : codeFontWeights[c];
                cEntry["style"] = "normal";
                cEntry["sha256"] = cHash;
                fontManifest.Add(cEntry);
            }
            string fontManifestJson = MiniJson.Stringify(fontManifest);
            replacements[".vite/build/claude-rtl/fonts.json"] = Encoding.UTF8.GetBytes(fontManifestJson);

            long patchedQwLen = 0;
            if (applyQuickEntry)
            {
                OrderedDictionary qwNode = GetAsarNode(srcAsar.Root, ".vite/build/quickWindow.js");
                if (qwNode != null)
                {
                    string origQw = Encoding.UTF8.GetString(ReadAsarEntryBytes(asarInPath, qwNode, srcAsar.DataOffset));
                    string qwBlock = BuildPreloadLoaderBlock("/* === CLAUDE_RTL_QUICKWIN_START === */", "/* === CLAUDE_RTL_QUICKWIN_END === */", engineText, false);
                    byte[] patchedQwBytes = Encoding.UTF8.GetBytes(InjectBeforeSourceMap(origQw, qwBlock, "//# sourceMappingURL=quickWindow.js.map"));
                    replacements[".vite/build/quickWindow.js"] = patchedQwBytes;
                    patchedQwLen = patchedQwBytes.Length;
                }
            }

            OrderedDictionary markerObj = new OrderedDictionary(StringComparer.Ordinal);
            markerObj["tool"] = "ClaudeRTL";
            markerObj["schemaVersion"] = 4L;
            markerObj["packageVersion"] = packageVersion ?? "unknown";
            markerObj["patchedAt"] = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
            markerObj["fontCount"] = (long)(fontPaths.Length + codeFontPaths.Length);
            markerObj["codeFontCount"] = (long)codeFontPaths.Length;
            markerObj["fontSha256"] = (fontPaths.Length == 1 && codeFontPaths.Length == 0) ? combinedHashes.ToString() : Sha256Hex(Encoding.UTF8.GetBytes(combinedHashes.ToString()));
            markerObj["originalHeaderSha256"] = srcAsar.HeaderSha256;
            markerObj["applyQuickEntry"] = applyQuickEntry;
            replacements[MarkerRelPath] = Encoding.UTF8.GetBytes(MiniJson.Stringify(markerObj));

            // Deep clone header via roundtrip so original object stays pristine
            OrderedDictionary newHeader = (OrderedDictionary)MiniJson.Parse(Encoding.UTF8.GetString(srcAsar.JsonBytes));
            foreach (KeyValuePair<string, byte[]> kv in replacements)
            {
                OrderedDictionary placeholder = new OrderedDictionary(StringComparer.Ordinal);
                placeholder["size"] = (long)kv.Value.Length;
                placeholder["offset"] = "0";
                SetAsarFileNode(newHeader, kv.Key, placeholder);
            }

            List<CopyChunk> chunks = new List<CopyChunk>(3000);
            long currentOffset = 0;
            using (FileStream inStream = new FileStream(asarInPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                WalkAndBuild(newHeader, srcAsar.Root, "", replacements, chunks, inStream, srcAsar.DataOffset, ref currentOffset);

                byte[] newJsonBytes = Encoding.UTF8.GetBytes(MiniJson.Stringify(newHeader));
                string newHeaderSha256 = Sha256Hex(newJsonBytes);
                int alignedJsonSize = (newJsonBytes.Length + 3) & ~3;
                int pickleSize = alignedJsonSize + 8;
                int padBytes = alignedJsonSize - newJsonBytes.Length;

                byte[] outHdr = new byte[16];
                WriteUInt32LE(outHdr, 0, 4u);
                WriteUInt32LE(outHdr, 4, (uint)pickleSize);
                WriteUInt32LE(outHdr, 8, (uint)(pickleSize - 4));
                WriteUInt32LE(outHdr, 12, (uint)newJsonBytes.Length);

                using (FileStream outStream = new FileStream(asarOutPath, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    outStream.Write(outHdr, 0, 16);
                    outStream.Write(newJsonBytes, 0, newJsonBytes.Length);
                    if (padBytes > 0)
                    {
                        byte[] pad = new byte[padBytes];
                        outStream.Write(pad, 0, padBytes);
                    }
                    byte[] copyBuf = new byte[1024 * 1024];
                    for (int i = 0; i < chunks.Count; i++)
                    {
                        CopyChunk ch = chunks[i];
                        if (ch.Size <= 0) continue;
                        if (ch.IsBuffer)
                        {
                            outStream.Write(ch.Buffer, 0, ch.Buffer.Length);
                        }
                        else
                        {
                            inStream.Seek(ch.SrcOffset, SeekOrigin.Begin);
                            long rem = ch.Size;
                            while (rem > 0)
                            {
                                int toRead = (int)Math.Min(rem, (long)copyBuf.Length);
                                int n = inStream.Read(copyBuf, 0, toRead);
                                if (n <= 0) throw new EndOfStreamException("Short stream copy at offset " + ch.SrcOffset.ToString(CultureInfo.InvariantCulture));
                                outStream.Write(copyBuf, 0, n);
                                rem -= n;
                            }
                        }
                    }
                }

                // Update claude.exe ELECTRONICSAR hash (if present) and strip old Authenticode cert table
                byte[] outExeBytes = origExeBytes;
                if (exeInsp.IntegritySlotFound)
                {
                    byte[] hashAscii = Encoding.ASCII.GetBytes(newHeaderSha256);
                    if (hashAscii.Length != 64) throw new InvalidOperationException("Unexpected SHA-256 hex length");
                    outExeBytes = new byte[origExeBytes.Length];
                    Buffer.BlockCopy(origExeBytes, 0, outExeBytes, 0, origExeBytes.Length);
                    Buffer.BlockCopy(hashAscii, 0, outExeBytes, exeInsp.IntegrityValueFileOffset, 64);
                }
                outExeBytes = StripPeAuthenticodeSignatureBytes(outExeBytes);
                File.WriteAllBytes(exeOutPath, outExeBytes);

                // Post-write self-verification
                AsarInspectResult verify = Inspect(asarOutPath, exeOutPath);
                if (!verify.Ok) throw new InvalidDataException("Post-patch verification failed: " + verify.Error);
                if (exeInsp.IntegritySlotFound && !verify.IntegrityMatchesHeader)
                {
                    throw new InvalidDataException("Post-patch header SHA-256 mismatch with claude.exe integrity slot!");
                }

                AsarPatchResult res = new AsarPatchResult();
                res.Ok = true;
                res.AsarOutPath = asarOutPath;
                res.ExeOutPath = exeOutPath;
                res.AsarOutBytes = new FileInfo(asarOutPath).Length;
                res.ExeOutBytes = new FileInfo(exeOutPath).Length;
                res.OriginalHeaderSha256 = srcAsar.HeaderSha256;
                res.PatchedHeaderSha256 = newHeaderSha256;
                res.PatchedIndexPreBytes = patchedIdxBytes.Length;
                res.PatchedMainViewBytes = patchedMvBytes.Length;
                res.PatchedQuickWindowBytes = patchedQwLen;
                return res;
            }
        }
    }

    public static class LockInspector
    {
        private const int RmRebootReasonNone = 0;
        private const int CCH_RM_MAX_APP_NAME = 255;
        private const int CCH_RM_MAX_SVC_NAME = 63;
        private const int ERROR_MORE_DATA = 234;

        [StructLayout(LayoutKind.Sequential)]
        private struct RM_UNIQUE_PROCESS
        {
            public int dwProcessId;
            public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime;
        }

        private enum RM_APP_TYPE
        {
            RmUnknownApp = 0,
            RmMainWindow = 1,
            RmOtherWindow = 2,
            RmService = 3,
            RmExplorer = 4,
            RmConsole = 5,
            RmCritical = 1000
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct RM_PROCESS_INFO
        {
            public RM_UNIQUE_PROCESS Process;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_APP_NAME + 1)]
            public string strAppName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_SVC_NAME + 1)]
            public string strServiceShortName;
            public RM_APP_TYPE ApplicationType;
            public uint AppStatus;
            public uint TSSessionId;
            [MarshalAs(UnmanagedType.Bool)]
            public bool bRestartable;
        }

        [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
        private static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, string strSessionKey);

        [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
        private static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFileNames, uint nApplications, [In] RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);

        [DllImport("rstrtmgr.dll")]
        private static extern int RmGetList(uint dwSessionHandle, out uint pnProcInfoNeeded, ref uint pnProcInfo, [In, Out] RM_PROCESS_INFO[] rgAffectedApps, ref uint lpdwRebootReasons);

        [DllImport("rstrtmgr.dll")]
        private static extern int RmEndSession(uint pSessionHandle);

        public static string[] WhoIsLocking(string path)
        {
            List<string> results = new List<string>();
            uint handle = 0;
            string key = Guid.NewGuid().ToString("N", CultureInfo.InvariantCulture);
            int res = RmStartSession(out handle, 0, key);
            if (res != 0) return results.ToArray();
            try
            {
                string[] resources = new string[] { path };
                res = RmRegisterResources(handle, 1, resources, 0, null, 0, null);
                if (res != 0) return results.ToArray();
                uint pnProcInfoNeeded = 0;
                uint pnProcInfo = 0;
                uint lpdwRebootReasons = RmRebootReasonNone;
                res = RmGetList(handle, out pnProcInfoNeeded, ref pnProcInfo, null, ref lpdwRebootReasons);
                if (res == ERROR_MORE_DATA && pnProcInfoNeeded > 0)
                {
                    RM_PROCESS_INFO[] infos = new RM_PROCESS_INFO[pnProcInfoNeeded];
                    pnProcInfo = pnProcInfoNeeded;
                    res = RmGetList(handle, out pnProcInfoNeeded, ref pnProcInfo, infos, ref lpdwRebootReasons);
                    if (res == 0)
                    {
                        for (int i = 0; i < (int)pnProcInfo; i++)
                        {
                            string svc = infos[i].strServiceShortName;
                            string app = infos[i].strAppName;
                            string label = string.IsNullOrEmpty(svc) ? app : (app + " [svc:" + svc + "]");
                            results.Add(label + " (PID " + infos[i].Process.dwProcessId.ToString(CultureInfo.InvariantCulture) + ")");
                        }
                    }
                }
            }
            catch
            {
                // Ignore Restart Manager errors and fall back cleanly
            }
            finally
            {
                try { RmEndSession(handle); } catch { }
            }
            return results.ToArray();
        }
    }
}
