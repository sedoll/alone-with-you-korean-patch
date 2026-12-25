param(
    [Parameter(Mandatory=$true)][string]$DataWinPath,
    [Parameter(Mandatory=$true)][string]$BundlePath
)

$ErrorActionPreference = "Stop"

$csharp = @"
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

public static class AwyPatcher
{
    private static readonly HashSet<string> ExcludedEnglish = new HashSet<string> { "Switch" };

    private static uint ReadU32(byte[] d, int off)
    {
        return BitConverter.ToUInt32(d, off);
    }

    private static void WriteU32(byte[] d, int off, uint v)
    {
        d[off] = (byte)(v & 0xFF);
        d[off + 1] = (byte)((v >> 8) & 0xFF);
        d[off + 2] = (byte)((v >> 16) & 0xFF);
        d[off + 3] = (byte)((v >> 24) & 0xFF);
    }

    private static void WriteU16(byte[] d, int off, ushort v)
    {
        d[off] = (byte)(v & 0xFF);
        d[off + 1] = (byte)((v >> 8) & 0xFF);
    }

    private static string ReadCStr(byte[] d, int ptr)
    {
        if (ptr <= 0 || ptr >= d.Length) return "";
        int end = ptr;
        while (end < d.Length && d[end] != 0) end++;
        return Encoding.UTF8.GetString(d, ptr, end - ptr);
    }

    private class Atlas
    {
        public List<string> FontNames = new List<string>();
        public ushort Width;
        public ushort Height;
        public uint Ascent;
        public uint LineHeight;
        public List<byte[]> GlyphsRaw = new List<byte[]>(); // 14 bytes each
        public ushort MinChar;
        public uint MaxChar;
        public byte[] Png;
    }

    private static void Align(MemoryStream ms, int baseOff, int align)
    {
        int rem = (int)((baseOff + ms.Length) % align);
        if (rem != 0)
        {
            byte[] pad = new byte[align - rem];
            ms.Write(pad, 0, pad.Length);
        }
    }

    public static void Patch(string dataWinPath, string bundlePath)
    {
        string bakPath = dataWinPath + ".bak";
        if (!File.Exists(bakPath))
        {
            File.Copy(dataWinPath, bakPath);
            Console.WriteLine("[백업 완료] " + bakPath);
        }
        else
        {
            Console.WriteLine("[원본 백업 사용] " + bakPath);
        }

        byte[] orig = File.ReadAllBytes(bakPath);
        if (orig.Length < 16 || Encoding.ASCII.GetString(orig, 0, 4) != "FORM")
            throw new Exception("유효한 GameMaker data.win 파일이 아닙니다.");

        // Parse chunks
        var chunks = new Dictionary<string, Tuple<int, int>>();
        int pos = 8;
        while (pos + 8 <= orig.Length)
        {
            string cname = Encoding.ASCII.GetString(orig, pos, 4);
            int csize = (int)ReadU32(orig, pos + 4);
            chunks[cname] = Tuple.Create(pos, csize);
            pos += 8 + csize;
        }

        // Load bundle 'AWYK'
        Dictionary<string, string> translations;
        var atlases = new List<Atlas>();
        using (var br = new BinaryReader(File.OpenRead(bundlePath)))
        {
            string magic = Encoding.ASCII.GetString(br.ReadBytes(4));
            if (magic != "AWYK") throw new Exception("잘못된 패치 번들 파일입니다.");
            uint ver = br.ReadUInt32();
            if (ver != 1) throw new Exception("지원하지 않는 패치 번들 버전: " + ver);

            int trLen = (int)br.ReadUInt32();
            string trJson = Encoding.UTF8.GetString(br.ReadBytes(trLen));
            var ser = new JavaScriptSerializer();
            ser.MaxJsonLength = int.MaxValue;
            translations = ser.Deserialize<Dictionary<string, string>>(trJson);

            int atlasCnt = (int)br.ReadUInt32();
            for (int i = 0; i < atlasCnt; i++)
            {
                var a = new Atlas();
                int nameCnt = (int)br.ReadUInt32();
                for (int n = 0; n < nameCnt; n++)
                {
                    int nlen = br.ReadUInt16();
                    a.FontNames.Add(Encoding.ASCII.GetString(br.ReadBytes(nlen)));
                }
                a.Width = br.ReadUInt16();
                a.Height = br.ReadUInt16();
                a.Ascent = br.ReadUInt32();
                a.LineHeight = br.ReadUInt32();
                int gcnt = (int)br.ReadUInt32();
                ushort minCh = ushort.MaxValue;
                uint maxCh = 0;
                for (int g = 0; g < gcnt; g++)
                {
                    byte[] raw14 = br.ReadBytes(14);
                    ushort ch = BitConverter.ToUInt16(raw14, 0);
                    if (ch < minCh) minCh = ch;
                    if (ch > maxCh) maxCh = ch;
                    a.GlyphsRaw.Add(raw14);
                }
                a.MinChar = minCh;
                a.MaxChar = maxCh;
                int pngLen = (int)br.ReadUInt32();
                a.Png = br.ReadBytes(pngLen);
                atlases.Add(a);
            }
        }

        // STRG info
        int strgHdr = chunks["STRG"].Item1;
        int strgSz = chunks["STRG"].Item2;
        int strgOff = strgHdr + 8;
        int strgCnt = (int)ReadU32(orig, strgOff);
        uint[] strgPtrs = new uint[strgCnt];
        for (int i = 0; i < strgCnt; i++)
            strgPtrs[i] = ReadU32(orig, strgOff + 4 + i * 4);

        var matched = new List<Tuple<int, string>>();
        for (int i = 0; i < strgCnt; i++)
        {
            int sp = (int)strgPtrs[i];
            int slen = (int)ReadU32(orig, sp);
            string en = Encoding.UTF8.GetString(orig, sp + 4, slen);
            if (ExcludedEnglish.Contains(en)) continue;
            string ko;
            if (translations.TryGetValue(en, out ko) && ko != null && ko != en)
            {
                matched.Add(Tuple.Create(i, ko));
            }
        }
        Console.WriteLine(string.Format("[문자열 매칭] {0} / {1}개 번역 적용", matched.Count, translations.Count));

        // Prefix [0 .. strgHdr]
        byte[] prefix = new byte[strgHdr];
        Buffer.BlockCopy(orig, 0, prefix, 0, strgHdr);

        // Build new STRG body
        var strgMs = new MemoryStream(strgSz + 2 * 1024 * 1024);
        strgMs.Write(orig, strgOff, strgSz);
        Align(strgMs, 0, 4);

        var oldToNewCstr = new Dictionary<uint, uint>();
        var strgPtrUpdates = new List<Tuple<int, uint>>();

        foreach (var kv in matched)
        {
            int sidx = kv.Item1;
            uint oldCstr = strgPtrs[sidx] + 4;
            uint newSp = (uint)(strgOff + strgMs.Length);
            byte[] enc = Encoding.UTF8.GetBytes(kv.Item2);
            byte[] lenBytes = BitConverter.GetBytes((uint)enc.Length);
            strgMs.Write(lenBytes, 0, 4);
            strgMs.Write(enc, 0, enc.Length);
            strgMs.WriteByte(0);
            Align(strgMs, 0, 4);
            strgPtrUpdates.Add(Tuple.Create(sidx, newSp));
            oldToNewCstr[oldCstr] = newSp + 4;
        }

        // Patch UILR string pointers in prefix
        if (chunks.ContainsKey("UILR"))
        {
            int uHdr = chunks["UILR"].Item1;
            int uSz = chunks["UILR"].Item2;
            int uPatched = 0;
            for (int off = uHdr + 8; off <= uHdr + 8 + uSz - 4; off += 4)
            {
                uint val = ReadU32(prefix, off);
                uint rep;
                if (oldToNewCstr.TryGetValue(val, out rep))
                {
                    WriteU32(prefix, off, rep);
                    uPatched++;
                }
            }
            Console.WriteLine("[UI 레이어] " + uPatched + "개 텍스트 포인터 갱신");
        }

        // Parse FONT
        int fontHdr = chunks["FONT"].Item1;
        int fontOff = fontHdr + 8;
        int fontCnt = (int)ReadU32(orig, fontOff);
        uint[] fontPtrs = new uint[fontCnt];
        var fontNameToIdx = new Dictionary<string, int>();
        for (int i = 0; i < fontCnt; i++)
        {
            fontPtrs[i] = ReadU32(orig, fontOff + 4 + i * 4);
            string fn = ReadCStr(orig, (int)ReadU32(orig, (int)fontPtrs[i]));
            fontNameToIdx[fn] = i;
        }

        // TXTR info
        int txtrHdr = chunks["TXTR"].Item1;
        int txtrOff = txtrHdr + 8;
        int oldTcnt = (int)ReadU32(orig, txtrOff);
        uint[] oldTptrs = new uint[oldTcnt];
        for (int i = 0; i < oldTcnt; i++)
            oldTptrs[i] = ReadU32(orig, txtrOff + 4 + i * 4);

        var newTextures = new List<Tuple<byte[], ushort, ushort, uint>>();
        var updatedTpag = new HashSet<int>();
        int fontsPatched = 0;

        foreach (var a in atlases)
        {
            uint texId = (uint)(oldTcnt + newTextures.Count);
            bool used = false;
            foreach (var fname in a.FontNames)
            {
                int fi;
                if (!fontNameToIdx.TryGetValue(fname, out fi)) continue;
                used = true;
                int oldFp = (int)fontPtrs[fi];
                int tpagPtr = (int)ReadU32(orig, oldFp + 28);

                if (!updatedTpag.Contains(tpagPtr))
                {
                    WriteU16(prefix, tpagPtr + 0, 0);
                    WriteU16(prefix, tpagPtr + 2, 0);
                    WriteU16(prefix, tpagPtr + 4, a.Width);
                    WriteU16(prefix, tpagPtr + 6, a.Height);
                    WriteU16(prefix, tpagPtr + 8, 0);
                    WriteU16(prefix, tpagPtr + 10, 0);
                    WriteU16(prefix, tpagPtr + 12, a.Width);
                    WriteU16(prefix, tpagPtr + 14, a.Height);
                    WriteU16(prefix, tpagPtr + 16, a.Width);
                    WriteU16(prefix, tpagPtr + 18, a.Height);
                    WriteU16(prefix, tpagPtr + 20, (ushort)texId);
                    updatedTpag.Add(tpagPtr);
                }

                Align(strgMs, 0, 4);
                uint newFp = (uint)(strgOff + strgMs.Length);
                WriteU32(prefix, fontOff + 4 + fi * 4, newFp);

                byte[] hdr60 = new byte[60];
                Buffer.BlockCopy(orig, oldFp, hdr60, 0, 60);
                WriteU16(hdr60, 20, a.MinChar);
                WriteU32(hdr60, 24, a.MaxChar);
                WriteU32(hdr60, 44, a.Ascent);
                WriteU32(hdr60, 52, a.LineHeight);
                WriteU32(hdr60, 56, (uint)a.GlyphsRaw.Count);
                strgMs.Write(hdr60, 0, 60);

                int gcnt = a.GlyphsRaw.Count;
                uint firstGlyphAbs = (uint)(strgOff + strgMs.Length + gcnt * 4);
                for (int gi = 0; gi < gcnt; gi++)
                {
                    byte[] gpBytes = BitConverter.GetBytes((uint)(firstGlyphAbs + gi * 18));
                    strgMs.Write(gpBytes, 0, 4);
                }
                byte[] zero4 = new byte[4];
                for (int gi = 0; gi < gcnt; gi++)
                {
                    strgMs.Write(a.GlyphsRaw[gi], 0, 14);
                    strgMs.Write(zero4, 0, 4);
                }
                Align(strgMs, 0, 4);
                fontsPatched++;
            }
            if (used)
            {
                newTextures.Add(Tuple.Create(a.Png, a.Width, a.Height, texId));
            }
        }
        Console.WriteLine(string.Format("[폰트 패치] {0}개 폰트 / {1}개 한글 아틀라스 적용", fontsPatched, newTextures.Count));

        // Update TGIN 'default'
        int tginHdr = chunks["TGIN"].Item1;
        int tginOff = tginHdr + 8;
        int tginCnt = (int)ReadU32(orig, tginOff + 4);
        int defaultTginPtr = -1;
        for (int i = 0; i < tginCnt; i++)
        {
            int tp = (int)ReadU32(orig, tginOff + 8 + i * 4);
            string tname = ReadCStr(orig, (int)ReadU32(orig, tp));
            if (tname == "default") { defaultTginPtr = tp; break; }
        }
        if (defaultTginPtr < 0) throw new Exception("TGIN에서 default 텍스처 그룹을 찾을 수 없습니다.");

        int oldTlistPtr = (int)ReadU32(orig, defaultTginPtr + 16);
        int oldTlistCnt = (int)ReadU32(orig, oldTlistPtr);
        var newTlist = new List<uint>();
        for (int i = 0; i < oldTlistCnt; i++)
            newTlist.Add(ReadU32(orig, oldTlistPtr + 4 + i * 4));
        foreach (var nt in newTextures)
            newTlist.Add(nt.Item4);

        Align(strgMs, 0, 4);
        uint newTlistAbs = (uint)(strgOff + strgMs.Length);
        WriteU32(prefix, defaultTginPtr + 16, newTlistAbs);
        strgMs.Write(BitConverter.GetBytes((uint)newTlist.Count), 0, 4);
        foreach (var tid in newTlist)
            strgMs.Write(BitConverter.GetBytes(tid), 0, 4);

        Align(strgMs, 0, 16);
        byte[] strgBody = strgMs.ToArray();
        foreach (var u in strgPtrUpdates)
            WriteU32(strgBody, 4 + u.Item1 * 4, u.Item2);

        // Build TXTR
        int newTxtrHdr = strgHdr + 8 + strgBody.Length;
        int newTxtrOff = newTxtrHdr + 8;
        int newTcnt = oldTcnt + newTextures.Count;

        var txtrMs = new MemoryStream(chunks["TXTR"].Item2 + 12 * 1024 * 1024);
        txtrMs.Write(BitConverter.GetBytes((uint)newTcnt), 0, 4);
        byte[] ptrPlaceholder = new byte[newTcnt * 4];
        txtrMs.Write(ptrPlaceholder, 0, ptrPlaceholder.Length);

        int[] entryRelOffsets = new int[newTcnt];
        uint[][] oldEntries = new uint[oldTcnt][];
        for (int i = 0; i < oldTcnt; i++)
        {
            entryRelOffsets[i] = (int)txtrMs.Length;
            oldEntries[i] = new uint[7];
            for (int f = 0; f < 7; f++)
            {
                oldEntries[i][f] = ReadU32(orig, (int)oldTptrs[i] + f * 4);
                txtrMs.Write(BitConverter.GetBytes(oldEntries[i][f]), 0, 4);
            }
        }
        for (int i = 0; i < newTextures.Count; i++)
        {
            int ti = oldTcnt + i;
            entryRelOffsets[ti] = (int)txtrMs.Length;
            var nt = newTextures[i];
            uint[] fields = new uint[] { 0, 0, (uint)nt.Item1.Length, nt.Item2, nt.Item3, (uint)(oldTlistCnt + i), 0 };
            for (int f = 0; f < 7; f++)
                txtrMs.Write(BitConverter.GetBytes(fields[f]), 0, 4);
        }

        uint[] newDataPtrs = new uint[newTcnt];
        for (int i = 0; i < oldTcnt; i++)
        {
            Align(txtrMs, newTxtrOff, 128);
            newDataPtrs[i] = (uint)(newTxtrOff + txtrMs.Length);
            txtrMs.Write(orig, (int)oldEntries[i][6], (int)oldEntries[i][2]);
        }
        for (int i = 0; i < newTextures.Count; i++)
        {
            int ti = oldTcnt + i;
            Align(txtrMs, newTxtrOff, 128);
            newDataPtrs[ti] = (uint)(newTxtrOff + txtrMs.Length);
            txtrMs.Write(newTextures[i].Item1, 0, newTextures[i].Item1.Length);
        }
        Align(txtrMs, 0, 16);
        byte[] txtrBody = txtrMs.ToArray();
        for (int i = 0; i < newTcnt; i++)
        {
            WriteU32(txtrBody, 4 + i * 4, (uint)(newTxtrOff + entryRelOffsets[i]));
            WriteU32(txtrBody, entryRelOffsets[i] + 24, newDataPtrs[i]);
        }

        // Relocate AUDO
        int audoHdr = chunks["AUDO"].Item1;
        int audoSz = chunks["AUDO"].Item2;
        int newAudoHdr = newTxtrHdr + 8 + txtrBody.Length;
        int deltaAudo = newAudoHdr - audoHdr;
        byte[] audoBody = new byte[audoSz];
        Buffer.BlockCopy(orig, audoHdr + 8, audoBody, 0, audoSz);
        int acnt = (int)ReadU32(audoBody, 0);
        for (int i = 0; i < acnt; i++)
        {
            uint oldAp = ReadU32(audoBody, 4 + i * 4);
            WriteU32(audoBody, 4 + i * 4, (uint)((long)oldAp + deltaAudo));
        }

        // Write final data.win
        uint totalSize = (uint)(prefix.Length + 8 + strgBody.Length + 8 + txtrBody.Length + 8 + audoBody.Length);
        WriteU32(prefix, 4, totalSize - 8);

        string tmpPath = dataWinPath + ".tmp";
        using (var fs = new FileStream(tmpPath, FileMode.Create, FileAccess.Write, FileShare.None))
        {
            fs.Write(prefix, 0, prefix.Length);
            fs.Write(Encoding.ASCII.GetBytes("STRG"), 0, 4);
            fs.Write(BitConverter.GetBytes((uint)strgBody.Length), 0, 4);
            fs.Write(strgBody, 0, strgBody.Length);
            fs.Write(Encoding.ASCII.GetBytes("TXTR"), 0, 4);
            fs.Write(BitConverter.GetBytes((uint)txtrBody.Length), 0, 4);
            fs.Write(txtrBody, 0, txtrBody.Length);
            fs.Write(Encoding.ASCII.GetBytes("AUDO"), 0, 4);
            fs.Write(BitConverter.GetBytes((uint)audoBody.Length), 0, 4);
            fs.Write(audoBody, 0, audoBody.Length);
        }
        File.Copy(tmpPath, dataWinPath, true);
        File.Delete(tmpPath);
        Console.WriteLine(string.Format("[패치 완료] {0} ({1:N0} bytes)", dataWinPath, totalSize));
    }
}
"@

Add-Type -TypeDefinition $csharp -ReferencedAssemblies "System.Web.Extensions"
[AwyPatcher]::Patch($DataWinPath, $BundlePath)
