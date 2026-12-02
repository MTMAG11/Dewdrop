import SwiftUI

// Lightweight charts drawn straight onto a Canvas.
//
// These replace Swift Charts: redrawing a Chart every second (as the live dashboard does) leaked memory on macOS 27
// (about 100 MB per minute with a handful of charts). A Canvas keeps no per-point objects, so redraws are free.

struct ChartLine {
    var values: [Double]
    var color: Color
    var fill = false
    var fillBase: Double? = nil        // value the filled area is anchored to (default: the bottom of the chart)
    var points = false
    var xs: [Double]? = nil            // optional x positions in 0...1 (default: evenly spaced)
    var width: CGFloat = 1.8
}

struct CanvasChart: View {
    let lines: [ChartLine]
    var yMin: Double
    var yMax: Double
    var height: CGFloat
    var ticks = 3
    var labelSide: Edge = .leading     // which side the y labels go on (.top = none)
    var format: (Double) -> String = { String(format: "%.0f", $0) }
    var xLabels: [(Double, String)] = []

    private let labelColor = Color.white.opacity(0.55)

    var body: some View {
        Canvas { ctx, size in
            let leftPad: CGFloat = labelSide == .leading ? 42 : 0
            let rightPad: CGFloat = labelSide == .trailing ? 36 : 0
            let bottomPad: CGFloat = xLabels.isEmpty ? 0 : 16
            let plot = CGRect(x: leftPad, y: 5, width: max(size.width - leftPad - rightPad, 1), height: max(size.height - bottomPad - 10, 1))
            let span = max(yMax - yMin, 0.000_1)
            func py(_ v: Double) -> CGFloat { plot.maxY - CGFloat((min(max(v, yMin), yMax) - yMin) / span) * plot.height }

            // grid lines and y labels
            if ticks > 0 {
                for i in 0...ticks {
                    let v = yMin + span * Double(i) / Double(ticks), y = py(v)
                    var g = Path(); g.move(to: CGPoint(x: plot.minX, y: y)); g.addLine(to: CGPoint(x: plot.maxX, y: y))
                    ctx.stroke(g, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    if labelSide == .leading {
                        ctx.draw(Text(format(v)).font(.system(size: 10)).foregroundStyle(labelColor), at: CGPoint(x: plot.minX - 6, y: y), anchor: .trailing)
                    } else if labelSide == .trailing {
                        ctx.draw(Text(format(v)).font(.system(size: 10)).foregroundStyle(labelColor), at: CGPoint(x: plot.maxX + 6, y: y), anchor: .leading)
                    }
                }
            }
            for (f, text) in xLabels {
                let x = plot.minX + CGFloat(f) * plot.width
                ctx.draw(Text(text).font(.system(size: 10)).foregroundStyle(labelColor), at: CGPoint(x: x, y: size.height - 2),
                         anchor: f < 0.05 ? .bottomLeading : (f > 0.95 ? .bottomTrailing : .bottom))
            }

            for line in lines where line.values.count > 1 || (line.points && !line.values.isEmpty) {
                let n = line.values.count
                let pts: [CGPoint] = line.values.enumerated().map { i, v in
                    let fx = line.xs.map { i < $0.count ? $0[i] : 1 } ?? (n > 1 ? Double(i) / Double(n - 1) : 0.5)
                    return CGPoint(x: plot.minX + CGFloat(fx) * plot.width, y: py(v))
                }
                var path = Path()
                if pts.count > 1 {
                    path.move(to: pts[0])
                    for i in 1..<pts.count {                                  // smooth through midpoints
                        let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
                        path.addQuadCurve(to: mid, control: pts[i - 1])
                    }
                    path.addLine(to: pts[pts.count - 1])
                    if line.fill {
                        let baseY = py(line.fillBase ?? yMin)
                        var area = path
                        area.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: baseY))
                        area.addLine(to: CGPoint(x: pts[0].x, y: baseY))
                        area.closeSubpath()
                        ctx.fill(area, with: .linearGradient(Gradient(colors: [line.color.opacity(0.45), line.color.opacity(0.02)]),
                                                             startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
                    }
                    ctx.stroke(path, with: .color(line.color), style: StrokeStyle(lineWidth: line.width, lineCap: .round, lineJoin: .round))
                }
                if line.points {
                    for p in pts { ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(line.color)) }
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Time-based charts

private let shortTime: DateFormatter = { let f = DateFormatter(); f.dateFormat = "h a"; return f }()
private let shortDay: DateFormatter = { let f = DateFormatter(); f.dateFormat = "MMM d"; return f }()

/// A few evenly spaced time labels across the span
func timeLabels(_ from: Date, _ to: Date, count: Int = 4) -> [(Double, String)] {
    let span = to.timeIntervalSince(from)
    guard span > 60, count > 1 else { return [] }
    let f = span > 2 * 86400 ? shortDay : shortTime
    return (0..<count).map { i in let fr = Double(i) / Double(count - 1); return (fr, f.string(from: from.addingTimeInterval(span * fr))) }
}

struct TimeSeriesChart: View {
    let points: [(Date, Double)]
    var color: Color = jgreen
    var fill = false
    var fillBase: Double? = nil
    var yMin: Double? = nil
    var yMax: Double? = nil
    var height: CGFloat = 120
    var markers = false
    var format: (Double) -> String = { String(format: "%.0f", $0) }

    var body: some View {
        let step = max(1, points.count / 500)                                  // at most ~500 points are drawn
        let points = step == 1 ? self.points : self.points.enumerated().filter { $0.offset % step == 0 || $0.offset == self.points.count - 1 }.map(\.element)
        let vals = points.map(\.1)
        let lo = yMin ?? min(vals.min() ?? 0, 0)
        let hi = yMax ?? max((vals.max() ?? 1) * 1.1, lo + 1)
        let t0 = points.first?.0 ?? Date(), t1 = points.last?.0 ?? Date()
        let span = max(t1.timeIntervalSince(t0), 1)
        let xs = points.map { $0.0.timeIntervalSince(t0) / span }
        CanvasChart(lines: [ChartLine(values: vals, color: color, fill: fill, fillBase: fillBase, points: markers, xs: xs)],
                    yMin: lo, yMax: hi, height: height, ticks: 3, labelSide: .leading, format: format, xLabels: timeLabels(t0, t1))
    }
}
