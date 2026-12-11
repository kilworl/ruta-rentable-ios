import Foundation

/// Ubica la tarjeta de oferta por COLOR a partir de la caja del precio (port de `detect_card` de ocr_oferta.py).
/// Trabaja sobre una `LumaGrid` reducida (~270 px de ancho): < 1 ms en el iPhone.
public enum OfferCardLocator {
    public struct Location: Equatable, Sendable {
        /// Rectángulo normalizado de la tarjeta (origen arriba-izquierda).
        public var rect: OCRRect
        public var background: UInt8
        public var darkMode: Bool
    }

    public enum Failure: String, Error, Sendable {
        case noSeed = "sin_semilla"
        case narrow = "ancho_insuficiente"
        case short = "alto_insuficiente"
    }

    /// - Parameter priceRect: caja normalizada del precio (la línea con "$" de letra más grande).
    public static func locate(in grid: LumaGrid, priceRect: OCRRect) -> Result<Location, Failure> {
        let W = grid.width
        let H = grid.height
        let x0 = Int(priceRect.minX * Double(W))
        let y0 = Int(priceRect.minY * Double(H))
        let x1 = Int(priceRect.maxX * Double(W))
        let y1 = Int(priceRect.maxY * Double(H))
        let h = max(3, y1 - y0)

        // 1. Semilla de color: franja sin texto justo encima del precio o a su derecha (la de menor varianza).
        struct Patch { let spread: Double; let median: UInt8; let cy: Int; let cx: Int }
        var patches: [Patch] = []
        let specs = [
            (y0 - Int(0.35 * Double(h)), y0 - Int(0.05 * Double(h)), x0, x1),
            ((y0 + y1) / 2 - h / 4, (y0 + y1) / 2 + h / 4, x1 + Int(0.3 * Double(h)), x1 + Int(1.2 * Double(h)))
        ]
        for (yaRaw, ybRaw, xaRaw, xbRaw) in specs {
            let ya = max(0, yaRaw), yb = min(H, ybRaw), xa = max(0, xaRaw), xb = min(W, xbRaw)
            guard yb - ya > 1, xb - xa > 1 else { continue }
            var values: [UInt8] = []
            values.reserveCapacity((yb - ya) * (xb - xa))
            for y in ya..<yb { for x in xa..<xb { values.append(grid[x, y]) } }
            let mean = values.reduce(0.0) { $0 + Double($1) } / Double(values.count)
            let variance = values.reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) } / Double(values.count)
            let sorted = values.sorted()
            let median: UInt8
            if sorted.count % 2 == 1 {
                median = sorted[sorted.count / 2]
            } else {
                median = UInt8((Int(sorted[sorted.count / 2 - 1]) + Int(sorted[sorted.count / 2])) / 2)
            }
            patches.append(Patch(spread: variance.squareRoot(), median: median, cy: (ya + yb) / 2, cx: (xa + xb) / 2))
        }
        guard let seed = patches.min(by: { $0.spread < $1.spread }) else { return .failure(.noSeed) }
        let bg = Int(seed.median)
        let tolerance = bg < 110 ? 16 : 10

        // 2. Máscara "color de fondo de la tarjeta".
        var mask = [UInt8](repeating: 0, count: W * H)
        for i in 0..<(W * H) where abs(Int(grid.pixels[i]) - bg) <= tolerance { mask[i] = 1 }

        // 3. Cierre morfológico (solo en la franja de filas que se usa) y extensión horizontal desde la semilla.
        let k = max(3, Int(0.035 * Double(W)))
        let kh = k / 2 + 1
        let bandTop = max(0, seed.cy - 3 - 2 * kh - 2)
        let bandBottom = min(H, seed.cy + 4 + 2 * kh + 2)
        let closed = closeBand(mask: mask, width: W, rowStart: bandTop, rowEnd: bandBottom, kw: k, kh: kh)
        var lefts: [Int] = []
        var rights: [Int] = []
        for yy in max(0, seed.cy - 3)..<min(H, seed.cy + 4) {
            let rowOffset = (yy - bandTop) * W
            var l = seed.cx
            while l > 0 && closed[rowOffset + l - 1] != 0 { l -= 1 }
            var r = seed.cx
            while r < W - 1 && closed[rowOffset + r + 1] != 0 { r += 1 }
            lefts.append(l)
            rights.append(r)
        }
        let cx0 = median(lefts)
        let cx1 = median(rights)
        guard Double(cx1 - cx0) >= 0.5 * Double(W) else { return .failure(.narrow) }

        // 4. Extensión vertical: márgenes internos izquierdo/derecho (sin texto) deben ser color de fondo.
        let cw = cx1 - cx0
        let sl = (cx0 + Int(0.006 * Double(cw)) + 1)..<(cx0 + Int(0.025 * Double(cw)) + 2)
        let sr = (cx1 - Int(0.025 * Double(cw)) - 1)..<(cx1 - Int(0.006 * Double(cw)))
        func stripMean(_ y: Int, _ range: Range<Int>) -> Double {
            let lo = max(0, range.lowerBound), hi = min(W, range.upperBound)
            guard hi > lo else { return 0 }
            var s = 0
            for x in lo..<hi { s += Int(mask[y * W + x]) }
            return Double(s) / Double(hi - lo)
        }
        func isCardRow(_ y: Int) -> Bool { stripMean(y, sl) > 0.6 && stripMean(y, sr) > 0.6 }
        let gapMax = max(2, Int(0.02 * Double(H)))
        func extend(_ step: Int) -> Int {
            var yy = seed.cy, lastOK = seed.cy, gap = 0
            while yy + step >= 0 && yy + step < H {
                yy += step
                if isCardRow(yy) {
                    lastOK = yy
                    gap = 0
                } else {
                    gap += 1
                    if gap > gapMax { break }
                }
            }
            return lastOK
        }
        let cy0 = extend(-1)
        let cy1 = extend(+1)
        guard cy1 - cy0 >= 2 * h else { return .failure(.short) }

        let rect = OCRRect(
            minX: Double(cx0) / Double(W),
            minY: Double(cy0) / Double(H),
            maxX: Double(cx1) / Double(W),
            maxY: Double(cy1) / Double(H)
        )
        return .success(Location(rect: rect, background: UInt8(bg), darkMode: bg < 110))
    }

    private static func median(_ values: [Int]) -> Int {
        let s = values.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Cierre (dilatación + erosión) con elemento rectangular kw x kh, restringido a las filas [rowStart, rowEnd).
    /// Devuelve solo esa franja (fila 0 = rowStart).
    static func closeBand(mask: [UInt8], width W: Int, rowStart: Int, rowEnd: Int, kw: Int, kh: Int) -> [UInt8] {
        let rows = max(0, rowEnd - rowStart)
        var band = Array(mask[(rowStart * W)..<(rowEnd * W)])
        // Dilatación/erosión 1D con suma acumulada: O(n) por pasada, independiente del tamaño del kernel.
        func pass(_ input: [UInt8], horizontal: Bool, size: Int, dilate: Bool) -> [UInt8] {
            var out = input
            let anchor = size / 2
            let lineCount = horizontal ? rows : W
            let lineLength = horizontal ? W : rows
            var prefix = [Int](repeating: 0, count: lineLength + 1)
            for line in 0..<lineCount {
                for t in 0..<lineLength {
                    let idx = horizontal ? line * W + t : t * W + line
                    prefix[t + 1] = prefix[t] + Int(input[idx])
                }
                for t in 0..<lineLength {
                    let lo = max(0, t - anchor)
                    let hi = min(lineLength, t + size - anchor)
                    let ones = prefix[hi] - prefix[lo]
                    let idx = horizontal ? line * W + t : t * W + line
                    // Fuera de la imagen no cuenta (igual que OpenCV con borde por defecto).
                    out[idx] = dilate ? (ones > 0 ? 1 : 0) : (ones == hi - lo ? 1 : 0)
                }
            }
            return out
        }
        band = pass(band, horizontal: true, size: kw, dilate: true)
        band = pass(band, horizontal: false, size: kh, dilate: true)
        band = pass(band, horizontal: true, size: kw, dilate: false)
        band = pass(band, horizontal: false, size: kh, dilate: false)
        return band
    }
}
