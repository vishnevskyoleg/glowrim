// Видео тестового окна средствами самой Windows: снимки экрана и кодировщик H.264 из Media Foundation.
// Пишется только место, закрытое окном теста. До и после каждого кадра проверяется, что поверх стоят лишь
// окна теста и Glowrim. Иначе кусок записи выбрасывается целиком. Звука нет.
// Кадры лежат в памяти, пока кусок не закончен без помех. На диск попадает только готовый файл.
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

namespace GlowrimTest
{
    [ComImport, Guid("2cd2d921-c447-44a7-a13c-4adabfc247e3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFAttributes
    {
        void GetItem(); void GetItemType(); void CompareItem(); void Compare(); void GetUINT32(); void GetUINT64(); void GetDouble();
        void GetGUID(); void GetStringLength(); void GetString(); void GetAllocatedString(); void GetBlobSize(); void GetBlob();
        void GetAllocatedBlob(); void GetUnknown(); void SetItem(); void DeleteItem(); void DeleteAllItems();
        void SetUINT32(ref Guid key, int value);
        void SetUINT64(ref Guid key, long value);
        void SetDouble(ref Guid key, double value);
        void SetGUID(ref Guid key, ref Guid value);
        void SetString(); void SetBlob(); void SetUnknown(); void LockStore(); void UnlockStore(); void GetCount(); void GetItemByIndex(); void CopyAllItems();
    }

    // Описание формата. Нужны только методы IMFAttributes, их порядок в таблице тот же.
    [ComImport, Guid("44ae0fa8-ea31-4109-8d2e-4cae4997c555"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFMediaType
    {
        void GetItem(); void GetItemType(); void CompareItem(); void Compare(); void GetUINT32(); void GetUINT64(); void GetDouble();
        void GetGUID(); void GetStringLength(); void GetString(); void GetAllocatedString(); void GetBlobSize(); void GetBlob();
        void GetAllocatedBlob(); void GetUnknown(); void SetItem(); void DeleteItem(); void DeleteAllItems();
        void SetUINT32(ref Guid key, int value);
        void SetUINT64(ref Guid key, long value);
        void SetDouble(ref Guid key, double value);
        void SetGUID(ref Guid key, ref Guid value);
    }

    [ComImport, Guid("045FA593-8799-42b8-BC8D-8968C6453507"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFMediaBuffer
    {
        void Lock(out IntPtr data, out int max, out int current);
        void Unlock();
        void GetCurrentLength(out int length);
        void SetCurrentLength(int length);
        void GetMaxLength(out int length);
    }

    [ComImport, Guid("c40a00f2-b93a-4d80-ae8c-5a1c634f58e4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFSample
    {
        void A1(); void A2(); void A3(); void A4(); void A5(); void A6(); void A7(); void A8(); void A9(); void A10();
        void A11(); void A12(); void A13(); void A14(); void A15(); void A16(); void A17(); void A18(); void A19(); void A20();
        void A21(); void A22(); void A23(); void A24(); void A25(); void A26(); void A27(); void A28(); void A29(); void A30();
        void GetSampleFlags(out int flags);
        void SetSampleFlags(int flags);
        void GetSampleTime(out long time);
        void SetSampleTime(long time);
        void GetSampleDuration(out long time);
        void SetSampleDuration(long time);
        void GetBufferCount(out int count);
        void GetBufferByIndex(int index, out IMFMediaBuffer buffer);
        void ConvertToContiguousBuffer(out IMFMediaBuffer buffer);
        void AddBuffer(IMFMediaBuffer buffer);
    }

    [ComImport, Guid("3137f1cd-fe5e-4805-a5d8-fb477448cb3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMFSinkWriter
    {
        void AddStream(IMFMediaType target, out int stream);
        void SetInputMediaType(int stream, IMFMediaType input, IntPtr parameters);
        void BeginWriting();
        void WriteSample(int stream, IMFSample sample);
        void SendStreamTick(int stream, long time);
        void PlaceMarker(int stream, IntPtr context);
        void NotifyEndOfSegment(int stream);
        void Flush(int stream);
        void Finish();
    }

    public static class Video
    {
        class Frame { public byte[] Jpeg; public long At; }

        [DllImport("mfplat.dll", PreserveSig = false)] static extern void MFStartup(int version, int flags);
        [DllImport("mfplat.dll", PreserveSig = false)] static extern void MFShutdown();
        [DllImport("mfplat.dll", PreserveSig = false)] static extern void MFCreateMediaType(out IMFMediaType type);
        [DllImport("mfplat.dll", PreserveSig = false)] static extern void MFCreateSample(out IMFSample sample);
        [DllImport("mfplat.dll", PreserveSig = false)] static extern void MFCreateMemoryBuffer(int size, out IMFMediaBuffer buffer);
        [DllImport("mfreadwrite.dll", PreserveSig = false, CharSet = CharSet.Unicode)]
        static extern void MFCreateSinkWriterFromURL(string url, IntPtr stream, IntPtr attributes, out IMFSinkWriter writer);
        [DllImport("gdi32.dll")] static extern bool StretchBlt(IntPtr to, int x, int y, int w, int h, IntPtr from, int sx, int sy, int sw, int sh, uint op);
        [DllImport("gdi32.dll")] static extern int SetStretchBltMode(IntPtr dc, int mode);
        [DllImport("gdi32.dll")] static extern bool SetBrushOrgEx(IntPtr dc, int x, int y, IntPtr old);

        const int Rate = 15;
        static readonly List<Frame> film = new List<Frame>(); // принятые куски подряд
        static List<Frame> scene;
        static Thread thread;
        static volatile bool recording;
        static bool captureTimedOut;
        static volatile string spoiled;
        static long length;     // длина принятого в миллисекундах
        static int width, height;

        public static int Width { get { return width; } }
        public static int Height { get { return height; } }
        public static double Seconds { get { return length / 1000.0; } }
        public static int Frames { get { return film.Count; } }

        public static void Begin()
        {
            End();
            Harness.Checkpoint();
            if (thread != null) throw new InvalidOperationException("предыдущая запись не остановилась");
            if (width == 0)
            {
                // Кодировщик Windows без видеокарты берет кадр до 1920x1088 и только четные стороны.
                double k = Math.Min(1.0, Math.Min(1920.0 / Harness.WorkWidth, 1080.0 / Harness.WorkHeight));
                width = (int)(Harness.WorkWidth * k) / 2 * 2; height = (int)(Harness.WorkHeight * k) / 2 * 2;
            }
            scene = new List<Frame>(); spoiled = null; recording = true;
            thread = new Thread(Record);
            thread.IsBackground = true;
            thread.Start();
        }

        // null: кусок принят. Иначе причина, по которой он выброшен.
        public static string End()
        {
            if (thread == null) return "запись не шла";
            recording = false;
            if (!thread.Join(3000))
            {
                captureTimedOut = true;
                return "запись не остановилась за 3 секунды";
            }
            thread = null;
            if (captureTimedOut)
            {
                captureTimedOut = false;
                scene = null;
                return "поздний фрагмент отброшен";
            }
            if (spoiled == null && scene.Count < 3) spoiled = "кадров слишком мало";
            if (spoiled == null)
            {
                foreach (Frame f in scene) { f.At += length; film.Add(f); }
                length = scene[scene.Count - 1].At + 1000 / Rate;
            }
            scene = null;
            return spoiled;
        }

        static void Record()
        {
            try
            {
                Harness.Dpi();
                ImageCodecInfo codec = Array.Find(ImageCodecInfo.GetImageEncoders(), delegate(ImageCodecInfo c) { return c.MimeType == "image/jpeg"; });
                EncoderParameters quality = new EncoderParameters(1);
                quality.Param[0] = new EncoderParameter(Encoder.Quality, 90L);
                System.Diagnostics.Stopwatch clock = System.Diagnostics.Stopwatch.StartNew();
                int strange = 0;
                using (Bitmap b = new Bitmap(width, height, PixelFormat.Format32bppRgb))
                    while (recording)
                    {
                        long at = clock.ElapsedMilliseconds;
                        if (Harness.Stopped) { spoiled = "тест остановлен"; return; }
                        if (!Harness.OnlyOurs()) { spoiled = "поверх окна теста встало чужое окно"; return; }
                        Shoot(b);
                        if (!Harness.OnlyOurs()) { spoiled = "поверх окна теста встало чужое окно"; return; }
                        if (Harness.Familiar(b))
                        {
                            strange = 0;
                            using (MemoryStream s = new MemoryStream())
                            {
                                b.Save(s, codec, quality);
                                Frame f = new Frame(); f.Jpeg = s.ToArray(); f.At = at;
                                scene.Add(f);
                            }
                        }
                        // Кадр в миг смены фона просто пропускаем. Несколько подряд значат, что в кадре чужое.
                        else if (++strange > 6) { spoiled = "в кадре не только окно теста"; return; }
                        int left = (int)(at + 1000 / Rate - clock.ElapsedMilliseconds);
                        if (left > 0) Thread.Sleep(left);
                    }
            }
            catch (Exception e) { spoiled = "запись прервалась: " + e.GetType().Name; }
        }

        static void Shoot(Bitmap b)
        {
            using (Graphics g = Graphics.FromImage(b))
            {
                IntPtr screen = Native.GetDC(IntPtr.Zero), to = g.GetHdc();
                SetStretchBltMode(to, 4);
                SetBrushOrgEx(to, 0, 0, IntPtr.Zero);
                StretchBlt(to, 0, 0, width, height, screen, Harness.WorkX, Harness.WorkY, Harness.WorkWidth, Harness.WorkHeight, 0x40CC0020);
                g.ReleaseHdc(to);
                Native.ReleaseDC(IntPtr.Zero, screen);
            }
        }

        // Пишет принятые куски в MP4. null: файл готов, иначе причина словами.
        public static string Save(string path, int megabytes)
        {
            if (film.Count == 0) return "ни одного куска записи не принято";
            string problem = null;
            string staged = path + "." + Guid.NewGuid().ToString("N") + ".mp4";
            Thread t = new Thread(delegate()
            {
                try { Encode(staged, megabytes); }
                catch (DllNotFoundException) { problem = "в этой Windows нет Media Foundation"; }
                catch (Exception e) { problem = "кодировщик Windows вернул ошибку " + e.GetType().Name + " 0x" + Marshal.GetHRForException(e).ToString("X8"); }
            });
            t.SetApartmentState(ApartmentState.MTA);
            t.IsBackground = true;
            t.Start();
            var wait = System.Diagnostics.Stopwatch.StartNew();
            while (!t.Join(100))
            {
                if (Harness.Stopped) { problem = "запись отменена"; break; }
                if (wait.ElapsedMilliseconds >= 240000) { problem = "кодировщик не закончил за 4 минуты"; break; }
            }
            if (problem == null)
            {
                try { File.Move(staged, path); }
                catch (Exception e) { problem = "не удалось сохранить видео: " + e.GetType().Name; }
            }
            if (problem != null && !t.IsAlive) try { File.Delete(staged); } catch (Exception) { }
            return problem;
        }

        static void Set(IMFMediaType t, string key, int value) { Guid k = new Guid(key); t.SetUINT32(ref k, value); }
        static void Set(IMFMediaType t, string key, int high, int low) { Guid k = new Guid(key); t.SetUINT64(ref k, ((long)high << 32) | (uint)low); }
        static void Set(IMFMediaType t, string key, string value) { Guid k = new Guid(key), v = new Guid(value); t.SetGUID(ref k, ref v); }

        static IMFMediaType Format(string subtype)
        {
            IMFMediaType t;
            MFCreateMediaType(out t);
            Set(t, "48eba18e-f8c9-4687-bf11-0a74c9f96a8f", "73646976-0000-0010-8000-00AA00389B71"); // видео
            Set(t, "f7e34c9a-42e8-4714-b74b-cb29d72c35e5", subtype);
            Set(t, "e2724bb8-e676-4806-b4b2-a8d6efb44ccd", 2);                // без чересстрочности
            Set(t, "1652c33d-d6b2-4012-b834-72030849a37d", width, height);
            Set(t, "c459a2e8-3d2c-4e44-b132-fee5156c7bb0", Rate, 1);
            Set(t, "c6376a1e-8d0a-4027-be45-6d9a0ad39bb6", 1, 1);
            return t;
        }

        static void Encode(string path, int megabytes)
        {
            MFStartup(0x20070, 0);
            try
            {
                IMFSinkWriter writer;
                int stream;
                MFCreateSinkWriterFromURL(path, IntPtr.Zero, IntPtr.Zero, out writer);
                IMFMediaType output = Format("34363248-0000-0010-8000-00AA00389B71"), input = Format("00000016-0000-0010-8000-00AA00389B71");
                double seconds = Math.Max(1, length / 1000.0);
                Set(output, "20332624-fb0d-4d9e-bd0d-cbf6786c102e", (int)Math.Min(4000000, megabytes * 8e6 * 0.9 / seconds));
                Set(input, "644b4e48-1e02-4516-b0eb-c01ca9d49ac6", width * 4);  // строки сверху вниз
                writer.AddStream(output, out stream);
                writer.SetInputMediaType(stream, input, IntPtr.Zero);
                writer.BeginWriting();
                int size = width * height * 4;
                byte[] line = new byte[width * 4];
                for (int i = 0; i < film.Count; i++)
                {
                    long next = i + 1 < film.Count ? film[i + 1].At : length;
                    IMFMediaBuffer buffer;
                    IMFSample sample;
                    MFCreateMemoryBuffer(size, out buffer);
                    IntPtr data;
                    int max, current;
                    buffer.Lock(out data, out max, out current);
                    using (MemoryStream s = new MemoryStream(film[i].Jpeg))
                    using (Bitmap b = new Bitmap(s))
                    {
                        BitmapData d = b.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
                        for (int y = 0; y < height; y++)
                        {
                            Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), line, 0, line.Length);
                            Marshal.Copy(line, 0, new IntPtr(data.ToInt64() + (long)y * line.Length), line.Length);
                        }
                        b.UnlockBits(d);
                    }
                    buffer.Unlock();
                    buffer.SetCurrentLength(size);
                    MFCreateSample(out sample);
                    sample.AddBuffer(buffer);
                    sample.SetSampleTime(film[i].At * 10000);
                    sample.SetSampleDuration(Math.Max(1, next - film[i].At) * 10000);
                    writer.WriteSample(stream, sample);
                    Marshal.ReleaseComObject(sample);
                    Marshal.ReleaseComObject(buffer);
                }
                writer.Finish();
                Marshal.ReleaseComObject(writer);
            }
            finally { MFShutdown(); }
        }
    }
}
