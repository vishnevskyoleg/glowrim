// Расчеты по снимкам тестового окна. Здесь нет обращений к Windows, поэтому
// этот файл проверяется отдельно, без запуска окон.
using System;
using System.Collections.Generic;

namespace GlowrimTest
{
    public class AlphaResult
    {
        public int Total, Clear, Translucent, Opaque, Gaps, GapsVisible, EdgeAlpha;
        public int BadAlpha;          // белый и черный снимки противоречат друг другу
        public double BlendShare;     // доля пикселей, совпавших с расчетом смешивания
        public int BlendMax;          // самое большое отличие в одном канале
        public byte[] Alpha;
    }

    public class LightResult
    {
        public int Frames, Changed, Missing;
        public double Min, Max, Step; // яркость ламп относительно ровного света
    }

    public static class Pixels
    {
        public const int Tolerance = 3;

        static int C(int p, int shift) { return (p >> shift) & 255; }

        public static double Luma(int p)
        {
            return 0.2126 * C(p, 16) + 0.7152 * C(p, 8) + 0.0722 * C(p, 0);
        }

        public static int Difference(int a, int b)
        {
            return Math.Max(Math.Abs(C(a, 16) - C(b, 16)),
                   Math.Max(Math.Abs(C(a, 8) - C(b, 8)), Math.Abs(C(a, 0) - C(b, 0))));
        }

        // Сколько пикселей отличается сильнее допуска.
        public static int CountDifferent(int[] a, int[] b, int tolerance)
        {
            if (a.Length != b.Length) throw new ArgumentException("size");
            int n = 0;
            for (int i = 0; i < a.Length; i++) if (Difference(a[i], b[i]) > tolerance) n++;
            return n;
        }

        // Один и тот же кадр на белом, черном и еще двух фонах.
        // Фон берем с пустых снимков: экран может отдать белый как 254, это не вина Glowrim.
        // alpha = 1 - (белый - черный) / (пустой белый - пустой черный). Два других фона проверяют расчет.
        public static AlphaResult Analyze(int w, int h, int[] white, int[] black, int[] emptyWhite, int[] emptyBlack, int[][] others, int[][] grounds)
        {
            AlphaResult r = new AlphaResult();
            r.Total = w * h;
            r.Alpha = new byte[w * h];
            for (int i = 0; i < w * h; i++)
            {
                int sum = 0, low = 255, high = 0;
                for (int s = 0; s <= 16; s += 8)
                {
                    int range = Math.Max(1, C(emptyWhite[i], s) - C(emptyBlack[i], s));
                    int a = Math.Max(0, Math.Min(255, 255 - (C(white[i], s) - C(black[i], s)) * 255 / range));
                    sum += a; low = Math.Min(low, a); high = Math.Max(high, a);
                }
                if (high - low > 2 * Tolerance) r.BadAlpha++;
                r.Alpha[i] = (byte)(sum / 3);
                if (r.Alpha[i] <= Tolerance) r.Clear++;
                else if (r.Alpha[i] >= 252) r.Opaque++;
                else r.Translucent++;
            }
            long good = 0, count = 0;
            for (int k = 0; k < others.Length; k++)
                for (int i = 0; i < w * h; i++)
                {
                    int worst = 0;
                    for (int s = 0; s <= 16; s += 8)
                    {
                        int expected = C(black[i], s) + ((C(grounds[k][i], s) - C(emptyBlack[i], s)) * (255 - r.Alpha[i]) + 127) / 255;
                        worst = Math.Max(worst, Math.Abs(Math.Min(255, expected) - C(others[k][i], s)));
                    }
                    if (worst <= Tolerance) good++;
                    r.BlendMax = Math.Max(r.BlendMax, worst);
                    count++;
                }
            r.BlendShare = count == 0 ? 0 : (double)good / count;

            // Просвет: пиксель, у которого слева и справа ближе 20 пикселей есть плотная хвоя.
            for (int y = 0; y < h; y++)
                for (int x = 1; x < w - 1; x++)
                {
                    int i = y * w + x;
                    if (r.Alpha[i] >= 200) continue;
                    if (!Near(r.Alpha, y * w, x, -1, w) || !Near(r.Alpha, y * w, x, 1, w)) continue;
                    r.Gaps++;
                    if (Luma(white[i]) - Luma(black[i]) >= 40) r.GapsVisible++;
                }
            // Жесткий край прямоугольника выдал бы себя на правой и нижней границе окна.
            for (int y = 0; y < h; y++) r.EdgeAlpha = Math.Max(r.EdgeAlpha, r.Alpha[y * w + w - 1]);
            for (int x = 0; x < w; x++) r.EdgeAlpha = Math.Max(r.EdgeAlpha, r.Alpha[(h - 1) * w + x]);
            return r;
        }

        static bool Near(byte[] alpha, int row, int x, int dir, int w)
        {
            for (int d = 1; d <= 20; d++)
            {
                int xx = x + d * dir;
                if (xx < 0 || xx >= w) return false;
                if (alpha[row + xx] >= 252) return true;
            }
            return false;
        }

        // Плотные пиксели: всего и самые яркие из них, то есть лампы.
        public static int[] Solid(byte[] alpha)
        {
            List<int> list = new List<int>();
            for (int i = 0; i < alpha.Length; i++) if (alpha[i] >= 252) list.Add(i);
            return list.ToArray();
        }

        // Самая высокая непрозрачность на правой и нижней границе окна Glowrim внутри большего снимка.
        public static int Border(byte[] alpha, int width, int w, int h)
        {
            int r = 0;
            for (int y = 0; y < h; y++) r = Math.Max(r, alpha[y * width + w - 1]);
            for (int x = 0; x < w; x++) r = Math.Max(r, alpha[(h - 1) * width + x]);
            return r;
        }

        // Все, что вне окна Glowrim, помечается плотным и не попадает в пустые места.
        public static byte[] Crop(byte[] alpha, int width, int w, int h)
        {
            byte[] r = (byte[])alpha.Clone();
            for (int i = 0; i < r.Length; i++) if (i % width >= w || i / width >= h) r[i] = 255;
            return r;
        }

        // Поле справа и снизу от окна Glowrim должно остаться чистым фоном.
        public static bool MarginClean(int[] image, int[] ground, int width, int w, int h)
        {
            for (int i = 0; i < image.Length; i++)
                if ((i % width >= w || i / width >= h) && Difference(image[i], ground[i]) > Tolerance) return false;
            return true;
        }

        // Пустые места внутри окна Glowrim: свет и тень там незаметны.
        public static int[] Empty(byte[] alpha)
        {
            List<int> list = new List<int>();
            for (int i = 0; i < alpha.Length; i++) if (alpha[i] <= 8) list.Add(i);
            return list.ToArray();
        }

        public static int[] Bulbs(byte[] alpha, int[] black)
        {
            int[] solid = Solid(alpha);
            if (solid.Length < 50) return new int[0];
            double[] light = new double[solid.Length];
            for (int i = 0; i < solid.Length; i++) light[i] = Luma(black[solid[i]]);
            double[] sorted = (double[])light.Clone();
            Array.Sort(sorted);
            double limit = sorted[(int)(sorted.Length * 0.97)];
            List<int> list = new List<int>();
            for (int i = 0; i < solid.Length; i++) if (light[i] >= limit) list.Add(solid[i]);
            return list.ToArray();
        }

        // Кадры сняты на черном фоне. Missing: в скольких кадрах ветка пропадала.
        public static LightResult Light(int[][] frames, int[] steady, int[] solid, int[] bulbs)
        {
            LightResult r = new LightResult();
            r.Frames = frames.Length;
            r.Min = double.MaxValue;
            double reference = Mean(steady, bulbs), last = -1;
            foreach (int[] f in frames)
            {
                double l = Mean(f, bulbs) / reference;
                r.Min = Math.Min(r.Min, l); r.Max = Math.Max(r.Max, l);
                if (last >= 0) r.Step = Math.Max(r.Step, Math.Abs(l - last));
                last = l;
                int visible = 0, empty = 0;
                foreach (int i in solid)
                {
                    if (Luma(steady[i]) < 12) continue;
                    visible++;
                    if (Luma(f[i]) < 2) empty++;
                }
                if (visible == 0 || empty > visible / 2) r.Missing++;
                if (CountDifferent(f, frames[0], 0) > 0) r.Changed++;
            }
            return r;
        }

        static double Mean(int[] image, int[] at)
        {
            double sum = 0;
            foreach (int i in at) sum += Luma(image[i]);
            return Math.Max(0.001, sum / Math.Max(1, at.Length));
        }

        // Точки для нажатий. Соседние точки не ближе gap, иначе два клика сольются в двойной.
        public static int[] Spread(int[] source, int count, int w, int h, int margin, int gap)
        {
            List<int> ok = new List<int>();
            foreach (int i in source)
            {
                int x = i % w, y = i / w;
                if (x >= margin && y >= margin && x < w - margin && y < h - margin) ok.Add(i);
            }
            int[] result = new int[ok.Count == 0 ? 0 : count];
            int at = 0, stride = Math.Max(1, (int)(ok.Count * 0.6180339));
            for (int n = 0; n < result.Length; n++)
            {
                for (int tries = 0; tries < 200; tries++)
                {
                    at = (at + stride + tries) % ok.Count;
                    if (n == 0) break;
                    int dx = ok[at] % w - result[n - 1] % w, dy = ok[at] / w - result[n - 1] / w;
                    if (Math.Abs(dx) > gap || Math.Abs(dy) > gap) break;
                }
                result[n] = ok[at];
            }
            return result;
        }
    }
}
