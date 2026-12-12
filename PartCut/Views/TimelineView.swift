import SwiftUI

/// Filmstrip with clip bands, draggable start/end handles of the selected clip and a playhead you can scrub.
struct TimelineStrip: View {
    @ObservedObject var model: EditorModel
    @State private var target: DragTarget?

    enum DragTarget: Equatable { case playhead, start(UUID), end(UUID) }

    private let height: CGFloat = 70
    private let grab: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let dur = max(model.project.durationMs, 1)
            ZStack(alignment: .topLeading) {
                filmstrip(width: w)
                ForEach(Array(model.project.segments.enumerated()), id: \.element.id) { pair in
                    band(index: pair.offset, segment: pair.element, width: w, duration: dur)
                }
                if let s = model.selected {
                    handle(isStart: true).offset(x: x(s.startMs, w, dur) - 9)
                    handle(isStart: false).offset(x: x(s.endMs, w, dur) - 9)
                }
                playhead.offset(x: x(model.currentMs, w, dur) - 1)
            }
            .frame(width: w, height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in changed(v, width: w, duration: dur) }
                    .onEnded { v in ended(v, width: w, duration: dur) }
            )
        }
        .frame(height: height)
    }

    private func x(_ ms: Int, _ w: CGFloat, _ dur: Int) -> CGFloat { CGFloat(ms) / CGFloat(dur) * w }
    private func ms(_ x: CGFloat, _ w: CGFloat, _ dur: Int) -> Int { Int((min(max(x, 0), w) / w * CGFloat(dur)).rounded()) }

    private func filmstrip(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if model.filmstrip.isEmpty {
                Rectangle().fill(Theme.panel2)
            } else {
                ForEach(Array(model.filmstrip.enumerated()), id: \.offset) { pair in
                    Image(uiImage: pair.element).resizable().scaledToFill()
                        .frame(width: width / CGFloat(max(model.filmstrip.count, 1)), height: height).clipped()
                }
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .background(Theme.panel2)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .opacity(0.9)
    }

    private func band(index: Int, segment s: Segment, width w: CGFloat, duration dur: Int) -> some View {
        let isSel = s.id == model.selectedID
        let color = Theme.color(index)
        let bw = max(3, x(s.endMs, w, dur) - x(s.startMs, w, dur))
        return RoundedRectangle(cornerRadius: 4)
            .fill(color.opacity(s.isEnabled ? (isSel ? 0.38 : 0.22) : 0.06))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(color.opacity(isSel ? 1 : 0.6), lineWidth: isSel ? 2.5 : 1))
            .overlay(alignment: .topLeading) {
                if bw > 18 {
                    Text("\(index + 1)").font(.system(size: 10, weight: .heavy)).foregroundColor(.black)
                        .padding(.horizontal, 4).background(Capsule().fill(color)).padding(3)
                }
            }
            .frame(width: bw, height: height)
            .offset(x: x(s.startMs, w, dur))
            .allowsHitTesting(false)
    }

    private func handle(isStart: Bool) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(Color.white)
            .frame(width: 18, height: height + 8)
            .overlay(
                VStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.black.opacity(0.55)).frame(width: 8, height: 2) } }
            )
            .shadow(color: .black.opacity(0.4), radius: 3)
            .offset(y: -4)
            .allowsHitTesting(false)
    }

    private var playhead: some View {
        VStack(spacing: 0) {
            Circle().fill(Theme.orange).frame(width: 12, height: 12)
            Rectangle().fill(Theme.orange).frame(width: 2, height: height - 8)
        }
        .offset(y: -4)
        .allowsHitTesting(false)
    }

    private func changed(_ v: DragGesture.Value, width w: CGFloat, duration dur: Int) {
        if target == nil {
            model.beginScrub()
            var chosen: DragTarget = .playhead
            if let s = model.selected {
                let ds = abs(v.startLocation.x - x(s.startMs, w, dur))
                let de = abs(v.startLocation.x - x(s.endMs, w, dur))
                if min(ds, de) < grab { chosen = ds <= de ? .start(s.id) : .end(s.id) }
            }
            target = chosen
        }
        let t = ms(v.location.x, w, dur)
        switch target {
        case .start(let id)?: model.moveHandle(id, isStart: true, toMs: t)
        case .end(let id)?: model.moveHandle(id, isStart: false, toMs: t)
        default: model.seek(toMs: t)
        }
    }

    private func ended(_ v: DragGesture.Value, width w: CGFloat, duration dur: Int) {
        let wasTap = abs(v.translation.width) < 6 && abs(v.translation.height) < 6
        if wasTap, target == .playhead || target == nil {
            let t = ms(v.location.x, w, dur)
            let hits = model.project.segments.filter { $0.startMs <= t && t <= $0.endMs }
            if let best = hits.min(by: { $0.durationMs < $1.durationMs }) { model.selectedID = best.id }
        }
        target = nil
        model.endScrub()
    }
}
