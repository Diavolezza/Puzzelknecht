import XCTest
@testable import PuzzleknechtCore

/// Kleiner deterministischer Zufallsgenerator für reproduzierbare Testbilder.
struct LCG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

/// Glattes Zufallsmuster: grobes Rauschen hochskaliert, zwei Oktaven.
func noisePlane(width: Int, height: Int, rng: inout LCG) -> Plane {
    func octave(_ gw: Int, _ gh: Int, _ amp: Float) -> Plane {
        var p = Plane(width: gw, height: gh)
        for i in 0..<p.data.count { p.data[i] = Float.random(in: 0...amp, using: &rng) }
        return p.resized(width: width, height: height)
    }
    let a = octave(max(2, width / 20), max(2, height / 20), 160)
    let b = octave(max(2, width / 6), max(2, height / 6), 80)
    return Plane(width: width, height: height, data: zip(a.data, b.data).map { $0 + $1 + 10 })
}

/// Maske eines inneren Teils im Ausschnitt mit Rand `m`: Nasen rechts und unten, Löcher links und oben.
func pieceMask(cell: Int, margin m: Int) -> Plane {
    let s = cell + 2 * m
    var p = Plane(width: s, height: s)
    for y in m..<(m + cell) { for x in m..<(m + cell) { p[x, y] = 1 } }
    let rad = Double(cell) * 0.15, off = Double(cell) * 0.16
    func disc(_ cx: Double, _ cy: Double, _ v: Float) {
        for y in 0..<s { for x in 0..<s where (Double(x) - cx) * (Double(x) - cx) + (Double(y) - cy) * (Double(y) - cy) <= rad * rad { p[x, y] = v } }
    }
    let mid = Double(m) + Double(cell) / 2
    disc(Double(m + cell) + off, mid, 1)      // rechts Nase
    disc(mid, Double(m + cell) + off, 1)      // unten Nase
    disc(Double(m) + off, mid, 0)             // links Loch
    disc(mid, Double(m) + off, 0)             // oben Loch
    // Hälse
    let neck = Int(Double(cell) * 0.09)
    for y in (Int(mid) - neck)...(Int(mid) + neck) {
        for x in (m + cell - 2)..<(m + cell + Int(off)) { p[x, y] = 1 }
        for x in m..<(m + Int(off)) { p[x, y] = 0 }
    }
    for x in (Int(mid) - neck)...(Int(mid) + neck) {
        for y in (m + cell - 2)..<(m + cell + Int(off)) { p[x, y] = 1 }
        for y in m..<(m + Int(off)) { p[x, y] = 0 }
    }
    return p
}

final class GridTests: XCTestCase {
    func testCandidatesUseExactPieceCount() {
        // 1000 Teile auf 68 × 48,5 cm: einziges plausibles Raster ist 40 × 25 (das Testpuzzle)
        let c = PuzzleGrid.candidates(pieceCount: 1000, aspect: 68.0 / 48.5)
        XCTAssertEqual(c, [PuzzleGrid(rows: 25, cols: 40)])
        // Seitenverhältnis aus einem leicht verzerrten Foto
        XCTAssertEqual(PuzzleGrid.candidates(pieceCount: 1000, aspect: 1.419).first, PuzzleGrid(rows: 25, cols: 40))
        // Hochformat
        XCTAssertEqual(PuzzleGrid.candidates(pieceCount: 1000, aspect: 48.5 / 68.0).first, PuzzleGrid(rows: 40, cols: 25))
        // nur genaue Teilezahlen
        for g in PuzzleGrid.candidates(pieceCount: 500, aspect: 1.4) { XCTAssertEqual(g.count, 500) }
        // Primzahl: kein Raster möglich; guess liefert trotzdem einen Ausgangswert zum Einstellen
        XCTAssertTrue(PuzzleGrid.candidates(pieceCount: 997, aspect: 1.4).isEmpty)
        XCTAssertGreaterThan(PuzzleGrid.guess(pieceCount: 997, aspect: 1.4).count, 900)
        XCTAssertEqual(PuzzleGrid.guess(pieceCount: 1000, aspect: 68.0 / 48.5), PuzzleGrid(rows: 25, cols: 40))
    }

    func testIndexAndRegion() {
        let g = PuzzleGrid(rows: 27, cols: 38)
        XCTAssertEqual(g.index(row: 2, col: 5), 2 * 38 + 5)
        let cell = g.cell(at: 81)
        XCTAssertEqual(cell.row, 2); XCTAssertEqual(cell.col, 5)
        for (r, c, er, ec) in [(0, 0, 0, 0), (26, 37, 2, 2), (13, 19, 1, 1)] {
            let reg = g.region(row: r, col: c)
            XCTAssertEqual(reg.row, er); XCTAssertEqual(reg.col, ec)
        }
    }
}

final class PlaneTests: XCTestCase {
    func testRot90MatchesNumpy() {
        // np.rot90([[1,2,3],[4,5,6]]) == [[3,6],[2,5],[1,4]]
        let p = Plane(width: 3, height: 2, data: [1, 2, 3, 4, 5, 6])
        let r = p.rotated90(1)
        XCTAssertEqual(r.width, 2)
        XCTAssertEqual(r.height, 3)
        XCTAssertEqual(r.data, [3, 6, 2, 5, 1, 4])
        XCTAssertEqual(p.rotated90(4), p)
        XCTAssertEqual(p.rotated90(2).data, [6, 5, 4, 3, 2, 1])
    }

    func testResizeKeepsMean() {
        let c = Plane(width: 8, height: 6, repeating: 7)
        XCTAssertTrue(c.resized(width: 4, height: 3).data.allSatisfy { abs($0 - 7) < 1e-4 })
        XCTAssertTrue(c.resized(width: 13, height: 9).data.allSatisfy { abs($0 - 7) < 1e-4 })
        var chk = Plane(width: 4, height: 4)
        for y in 0..<4 { for x in 0..<4 { chk[x, y] = Float((x + y) % 2) * 2 } }
        XCTAssertTrue(chk.resized(width: 2, height: 2).data.allSatisfy { abs($0 - 1) < 1e-4 })
    }

    func testRotateBackAndForth() {
        var rng = LCG(state: 1)
        let p = noisePlane(width: 80, height: 60, rng: &rng)
        let back = p.rotated(degrees: 30).rotated(degrees: -30)
        // Mitte vergleichen (Ränder sind abgeschnitten bzw. aufgefüllt)
        let cx = back.width / 2, cy = back.height / 2
        XCTAssertEqual(back[cx, cy], p[40, 30], accuracy: 6)
    }

    func testErodeShrinksSquare() {
        var p = Plane(width: 20, height: 20)
        for y in 5..<15 { for x in 5..<15 { p[x, y] = 1 } }
        let e = p.eroded(size: 3)
        XCTAssertEqual(e.setCount, 8 * 8)
        let bb = e.boundingBox!
        XCTAssertEqual([bb.x0, bb.y0, bb.x1, bb.y1], [6, 6, 14, 14])
    }
}

final class PieceTests: XCTestCase {
    func testBodyIgnoresTabsAndFindsStraightEdges() {
        let m = pieceMask(cell: 60, margin: 20)
        let (body, flats) = PieceShape.body(mask: m)
        XCTAssertEqual(Double(body.x0), 20, accuracy: 1)
        XCTAssertEqual(Double(body.y0), 20, accuracy: 1)
        XCTAssertEqual(Double(body.x1), 80, accuracy: 1)
        XCTAssertEqual(Double(body.y1), 80, accuracy: 1)
        XCTAssertFalse(flats.any, "inneres Teil hat keine gerade Außenkante")

        // Randteil: oben gerade (Loch oben auffüllen)
        var edge = m
        for y in 20..<40 { for x in 20..<80 { edge[x, y] = 1 } }
        let (_, f2) = PieceShape.body(mask: edge)
        XCTAssertTrue(f2.top)
        XCTAssertFalse(f2.bottom || f2.left || f2.right)
    }

    func testAlignmentAngleUndoesRotation() {
        let m = pieceMask(cell: 60, margin: 25)
        for angle in [17.0, -8.0, 33.0] {
            let rotated = m.rotated(degrees: angle).thresholded()
            let a = PieceShape.alignmentAngle(mask: rotated)
            // a gleicht die Drehung aus (modulo 90°)
            var d = (a + angle).truncatingRemainder(dividingBy: 90)
            if d > 45 { d -= 90 }
            if d < -45 { d += 90 }
            XCTAssertEqual(d, 0, accuracy: 1.0, "Drehung \(angle)° → geschätzt \(a)°")
        }
    }
}

final class PosterOutlineTests: XCTestCase {
    /// Buntes Motiv auf beigem Tisch, leicht schräg: die vier Ecken werden gefunden.
    func testFindsPosterOnTable() {
        var rng = LCG(state: 7)
        let W = 400, H = 300
        var img = RGBImage(width: W, height: H)
        // Tisch: beige mit leichtem Rauschen
        for i in 0..<(W * H) {
            img.r.data[i] = 205 + Float.random(in: -6...6, using: &rng)
            img.g.data[i] = 185 + Float.random(in: -6...6, using: &rng)
            img.b.data[i] = 150 + Float.random(in: -6...6, using: &rng)
        }
        // Motiv: Viereck mit Ecken (40,30) (370,40) (360,270) (30,260), buntes Muster
        let corners = [(40.0, 30.0), (370.0, 40.0), (360.0, 270.0), (30.0, 260.0)]
        let pr = noisePlane(width: W, height: H, rng: &rng), pg = noisePlane(width: W, height: H, rng: &rng)
        func inside(_ x: Double, _ y: Double) -> Bool {
            for i in 0..<4 {
                let (ax, ay) = corners[i], (bx, by) = corners[(i + 1) % 4]
                if (bx - ax) * (y - ay) - (by - ay) * (x - ax) < 0 { return false }
            }
            return true
        }
        for y in 0..<H {
            for x in 0..<W where inside(Double(x) + 0.5, Double(y) + 0.5) {
                let i = y * W + x
                img.r.data[i] = pr.data[i] * 0.3
                img.g.data[i] = pg.data[i]
                img.b.data[i] = 220
            }
        }
        guard let found = PosterOutline.corners(in: img) else { return XCTFail("kein Motiv gefunden") }
        for (p, c) in zip(found, corners) {
            XCTAssertEqual(p.x, c.0, accuracy: 6, "\(found)")
            XCTAssertEqual(p.y, c.1, accuracy: 6, "\(found)")
        }
    }

    /// Ohne abgesetztes Motiv kein Ergebnis.
    func testNothingOnPlainTable() {
        let img = RGBImage(width: 200, height: 150, repeating: 180)
        XCTAssertNil(PosterOutline.corners(in: img))
    }
}

final class MatcherTests: XCTestCase {
    /// Künstliches Poster, ein Teil daraus ausgeschnitten, gedreht, vergrößert, mit Farbstich.
    func testFindsCutOutPiece() {
        findCutOutPieces(cellW: 40, cellH: 40)
    }

    /// Teile wie bei 40 × 25 auf 68 × 48,5 cm: höher als breit.
    func testFindsCutOutPieceWithRectangularCells() {
        findCutOutPieces(cellW: 36, cellH: 42)
    }

    func findCutOutPieces(cellW: Int, cellH: Int) {
        var rng = LCG(state: 42)
        let grid = PuzzleGrid(rows: 8, cols: 10)
        let cell = cellW
        let W = grid.cols * cellW, H = grid.rows * cellH
        let poster = RGBImage(r: noisePlane(width: W, height: H, rng: &rng),
                              g: noisePlane(width: W, height: H, rng: &rng),
                              b: noisePlane(width: W, height: H, rng: &rng))
        let prepared = PreparedPoster(poster: poster, grid: grid)

        for (row, col) in [(3, 6), (1, 2), (6, 8)] {
            let m = cell * 3 / 10
            // quadratisch ausschneiden, dann auf die Zellform strecken (Teil = eine Zelle plus Nasen)
            let sq = poster.paddedReplicate(m).cropped(x: col * cellW, y: row * cellH,
                                                       width: cellW + 2 * m, height: cellH + 2 * m)
            let crop = sq
            var mask = pieceMask(cell: cell, margin: m)
            mask = mask.resizedNearest(width: cellW + 2 * m, height: cellH + 2 * m)
            // wie ein Foto: größer, gedreht, anderer Farbstich, auf grauem Grund
            var img = crop.resized(width: crop.width * 3, height: crop.height * 3)
            var msk = mask.resized(width: crop.width * 3, height: crop.height * 3)
            img = RGBImage(r: img.r.mapped { $0 * 0.85 }, g: img.g, b: img.b.mapped { $0 * 1.1 })
            img = img.rotated90(1).rotated(degrees: 12, fill: 128)
            msk = msk.rotated90(1).rotated(degrees: 12)

            guard let piece = PreparedPiece(image: img, mask: msk) else { return XCTFail("Teil nicht vorbereitet") }
            let result = Matcher.locate(piece, in: prepared)
            XCTAssertEqual(result.candidates.first?.row, row, "Teil \(row),\(col): \(result.candidates)")
            XCTAssertEqual(result.candidates.first?.col, col)
            XCTAssertTrue(result.isConfident)
            // Kandidaten liegen mindestens 2 Zellen auseinander
            let c = result.candidates
            for i in 0..<c.count { for j in (i + 1)..<c.count {
                XCTAssertGreaterThanOrEqual(max(abs(c[i].row - c[j].row), abs(c[i].col - c[j].col)), 2)
            } }

            // gelegte Zelle wird nicht mehr vorgeschlagen
            let excl = Matcher.locate(piece, in: prepared, excluded: [grid.index(row: row, col: col)])
            XCTAssertFalse(excl.candidates.contains { $0.row == row && $0.col == col })
        }
    }
}

final class SimilarityTests: XCTestCase {
    /// Bekannte Abbildung: Maßstab 0,2, um 30° gedreht, verschoben; dazu Ausreißer.
    func testRansacFindsSimilarityDespiteOutliers() {
        let truth = Similarity(a: 0.2 * cos(.pi / 6), b: 0.2 * sin(.pi / 6), tx: 500, ty: 300)
        var rng = SplitMix64(seed: 7)
        func r(_ m: Double) -> Double { Double(rng.next() % 10_000) / 10_000 * m }
        var src: [Point2] = [], dst: [Point2] = []
        for _ in 0..<12 {
            let p = Point2(x: r(600), y: r(600))
            src.append(p); dst.append(truth.apply(p))
        }
        for _ in 0..<40 {
            src.append(Point2(x: r(600), y: r(600))); dst.append(Point2(x: r(2000), y: r(1500)))
        }
        guard let fit = Similarity.ransac(src: src, dst: dst, threshold: 3, scales: 0.15...0.3) else {
            return XCTFail("keine Abbildung gefunden")
        }
        XCTAssertGreaterThanOrEqual(fit.inliers, 12)
        XCTAssertEqual(fit.model.scale, 0.2, accuracy: 0.005)
        XCTAssertEqual(fit.model.angleDegrees, 30, accuracy: 1)
        let c = fit.model.apply(Point2(x: 300, y: 300))
        let e = truth.apply(Point2(x: 300, y: 300))
        XCTAssertEqual(c.x, e.x, accuracy: 1)
        XCTAssertEqual(c.y, e.y, accuracy: 1)
    }

    /// Ein Maßstab außerhalb des erlaubten Bereichs wird nicht akzeptiert.
    func testRansacRejectsImplausibleScale() {
        let truth = Similarity(a: 2, b: 0, tx: 0, ty: 0)
        let src = (0..<10).map { Point2(x: Double($0 * 13 % 97), y: Double($0 * 29 % 89)) }
        let dst = src.map { truth.apply($0) }
        XCTAssertNil(Similarity.ransac(src: src, dst: dst, threshold: 3, scales: 0.1...0.5))
    }
}

final class CalibrationTests: XCTestCase {
    /// Motiv um knapp eine halbe Zelle versetzt (wie beim King-Arthur-Poster): Der Versatz ergibt sich
    /// allein aus den gefundenen Lagen sicherer Teile, ohne zu wissen, wohin sie gehören.
    func testOffsetFromFoundPositionsAlone() {
        let obs = [
            GridCalibration.Observation(foundRow: 1.56, foundCol: 30.61, row: 0, col: 0),
            GridCalibration.Observation(foundRow: 9.67, foundCol: 37.64, row: 0, col: 0),
            GridCalibration.Observation(foundRow: 20.87, foundCol: 19.79, row: 0, col: 0),
        ]
        let cal = GridCalibration(observations: obs)
        XCTAssertTrue(cal.isKnown)
        XCTAssertEqual(cal.rowOffset, -0.306, accuracy: 0.01)
        XCTAssertEqual(cal.colOffset, -0.322, accuracy: 0.01)
        // Teil in Reihe 2, Spalte 35 (ab 0: 1, 34), gefunden bei 1,60 / 34,45 (ab 1) = 0,60 / 33,45 (ab 0)
        XCTAssertEqual(GridCalibration().cell(row: 0.60, col: 33.45).col, 33)
        XCTAssertEqual(cal.cell(row: 0.60, col: 33.45).row, 1)
        XCTAssertEqual(cal.cell(row: 0.60, col: 33.45).col, 34)
    }

    /// Nachkommaanteile um 0,6 ergeben −0,4, auch über die Zellgrenze hinweg gemittelt.
    func testCircularMean() {
        let cal = GridCalibration(observations: [
            GridCalibration.Observation(foundRow: 0.58, foundCol: 3.45, row: 0, col: 0),
            GridCalibration.Observation(foundRow: 1.62, foundCol: 7.55, row: 0, col: 0),
        ])
        XCTAssertEqual(cal.rowOffset, -0.4, accuracy: 0.001)
        XCTAssertEqual(abs(cal.colOffset), 0.5, accuracy: 0.001)
    }

    func testUnknownWithFewerThanTwo() {
        let cal = GridCalibration(observations: [GridCalibration.Observation(foundRow: 2.6, foundCol: 7.6, row: 0, col: 0)])
        XCTAssertFalse(cal.isKnown)
        XCTAssertEqual(cal.cell(row: 2.4, col: 7.6).row, 2)
        XCTAssertEqual(cal.cell(row: 2.4, col: 7.6).col, 8)
    }
}

final class StraightEdgeTests: XCTestCase {
    /// Randteil, leicht schräg fotografiert: gerade linke Kante um 4° geneigt, rechts eine Nase,
    /// oben ein Loch. Die linke Kante muss als gerade erkannt werden, die anderen nicht.
    func testSlightlyTiltedEdgeIsStraight() {
        let W = 200, H = 200
        var m = Plane(width: W, height: H)
        let tilt = tan(4.0 * Double.pi / 180)
        for y in 30..<170 {
            let left = 40 + Int((Double(y - 30) * tilt).rounded())
            for x in left..<160 { m[x, y] = 1 }
        }
        // Nase rechts
        for y in 85..<115 { for x in 160..<185 { m[x, y] = 1 } }
        // Loch oben
        for y in 30..<55 { for x in 85..<115 { m[x, y] = 0 } }
        let (_, f) = PieceShape.body(mask: m)
        XCTAssertTrue(f.left, "linke Kante")
        XCTAssertFalse(f.right, "Nase")
        XCTAssertFalse(f.top, "Loch")
        XCTAssertTrue(f.bottom, "untere Kante ist hier ebenfalls gerade")
    }
}

final class LocalCheckTests: XCTestCase {
    func testClearWinnerIsPromoted() {
        XCTAssertEqual(PosterKeypoints.localWinner([0, 21, 0, 3]), 1)   // dunkles Laub
        XCTAssertEqual(PosterKeypoints.localWinner([16, 4, 0]), 0)      // Ocker
    }

    func testCloseOrWeakResultsAreIgnored() {
        XCTAssertNil(PosterKeypoints.localWinner([8, 5, 0]))      // weniger als das Doppelte
        XCTAssertEqual(PosterKeypoints.localWinner([17, 8, 0]), 0) // dunkles Laub mit Versatz
        XCTAssertNil(PosterKeypoints.localWinner([19, 18, 2]))    // zwei gleich gute Stellen
        XCTAssertNil(PosterKeypoints.localWinner([7, 0, 0]))      // zu wenige Punkte
        XCTAssertNil(PosterKeypoints.localWinner([]))
    }

    func testNeighbourWindowDoesNotCount() {
        // Der Ausschnitt der Nachbarzelle überlappt und findet fast dieselben Punkte
        let cells = [(row: 13, col: 34), (row: 13, col: 33), (row: 11, col: 34), (row: 7, col: 30)]
        XCTAssertEqual(PosterKeypoints.localWinner([17, 9, 8, 2], cells: cells), 0)
        XCTAssertNil(PosterKeypoints.localWinner([17, 9, 8, 2]))
        XCTAssertNil(PosterKeypoints.localWinner([17, 9, 8, 9], cells: cells))
    }
}

final class GridGuessTests: XCTestCase {
    func testThousandPiecesFollowFormat() {
        XCTAssertEqual(PuzzleGrid.guess(pieceCount: 1000, aspect: 68.0 / 48.5), PuzzleGrid(rows: 25, cols: 40))
        XCTAssertEqual(PuzzleGrid.guess(pieceCount: 1000, aspect: 48.5 / 68.0), PuzzleGrid(rows: 40, cols: 25))
    }
}

final class PieceMaskTests: XCTestCase {
    /// Buntes Teil mit hellem Fleck auf grauem, leicht verlaufendem Tisch
    func testPieceOnPlainTable() {
        let w = 400, h = 300
        var img = RGBImage(width: w, height: h)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                let t = Float(200 + x / 40)   // Lichtverlauf
                img.r.data[i] = t; img.g.data[i] = t; img.b.data[i] = t - 5
                let dx = x - 200, dy = y - 150
                if abs(dx) < 60 && abs(dy) < 50 || (dx - 75) * (dx - 75) + dy * dy < 225 {
                    img.r.data[i] = 40; img.g.data[i] = 70; img.b.data[i] = 150
                    if abs(dx) < 10 && abs(dy) < 10 { img.r.data[i] = t; img.g.data[i] = t; img.b.data[i] = t - 5 }
                }
            }
        }
        let m = PosterOutline.pieceMask(in: img)
        XCTAssertNotNil(m)
        guard let m, let box = m.boundingBox else { return }
        XCTAssertEqual(box.x0, 140, accuracy: 4)
        XCTAssertEqual(box.x1, 290, accuracy: 4)
        XCTAssertEqual(box.y0, 100, accuracy: 4)
        XCTAssertEqual(box.y1, 200, accuracy: 4)
        XCTAssertEqual(m[200, 150], 1)   // der helle Fleck gehört zum Teil
    }

    func testNothingOnTheTable() {
        XCTAssertNil(PosterOutline.pieceMask(in: RGBImage(width: 200, height: 200, repeating: 180)))
    }
}

final class InnerFrameTests: XCTestCase {
    typealias P = PosterOutline.Point

    /// Poster mit blauem Rand, weißer Linie und Bild darin; `frame` false: Bild bis an den Papierrand
    private func poster(frame: Bool) -> RGBImage {
        let w = 400, h = 300
        var img = RGBImage(width: w, height: h, repeating: 120)
        for y in 30..<270 {
            for x in 40..<360 {
                let i = y * w + x
                var (r, g, b): (Float, Float, Float) = (30, 50, 140)          // blauer Rand
                let inPicture = frame ? (x >= 70 && x < 330 && y >= 52 && y < 248) : true
                let onLine = frame && !inPicture && x >= 67 && x < 333 && y >= 49 && y < 251
                if onLine { (r, g, b) = (250, 250, 250) }
                if inPicture {
                    // Bild: weiche Farbverläufe mit etwas Struktur
                    let fx = Float(x), fy = Float(y)
                    r = 140 + 60 * sin(fx / 9) * cos(fy / 13)
                    g = 110 + 50 * sin(fy / 7 + fx / 23)
                    b = 90 + 40 * cos(fx / 17)
                }
                img.r.data[i] = r; img.g.data[i] = g; img.b.data[i] = b
            }
        }
        return img
    }

    func testFindsTheWhiteFrame() {
        let outer = [P(x: 40, y: 30), P(x: 360, y: 30), P(x: 360, y: 270), P(x: 40, y: 270)]
        guard let q = PosterOutline.innerFrame(in: poster(frame: true), outer: outer) else {
            return XCTFail("kein innerer Rahmen gefunden")
        }
        let expected = [P(x: 68, y: 50), P(x: 332, y: 50), P(x: 332, y: 250), P(x: 68, y: 250)]
        for (a, e) in zip(q, expected) {
            XCTAssertEqual(a.x, e.x, accuracy: 5)
            XCTAssertEqual(a.y, e.y, accuracy: 5)
        }
    }

    func testNoFrameWhenThePictureFillsThePoster() {
        let outer = [P(x: 40, y: 30), P(x: 360, y: 30), P(x: 360, y: 270), P(x: 40, y: 270)]
        XCTAssertNil(PosterOutline.innerFrame(in: poster(frame: false), outer: outer))
    }

    func testHomographyMapsCorners() {
        let src = [P(x: 0, y: 0), P(x: 100, y: 0), P(x: 100, y: 50), P(x: 0, y: 50)]
        let dst = [P(x: 10, y: 20), P(x: 210, y: 5), P(x: 230, y: 130), P(x: 0, y: 140)]
        guard let hmg = Homography(from: src, to: dst) else { return XCTFail() }
        for (s, d) in zip(src, dst) {
            let p = hmg.apply(s)
            XCTAssertEqual(p.x, d.x, accuracy: 1e-6)
            XCTAssertEqual(p.y, d.y, accuracy: 1e-6)
        }
    }
}
