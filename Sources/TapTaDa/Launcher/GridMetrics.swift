import AppKit
import TapTaDaCore

struct GridMetrics {
    let size: CGSize
    let centerX: CGFloat
    let pitchX: CGFloat
    let pitchY: CGFloat
    let firstY: CGFloat
    let icon: CGFloat
    let text: CGFloat
    let search: CGRect
    let dotsY: CGFloat
    let folderBox: CGRect
    let folderRows: Int
    let grid: GridSize

    init(size: CGSize, insets: NSEdgeInsets = .init(), grid: GridSize = .standard,
         folderRows: Int = 0, folderPaged: Bool = false) {
        self.size = size
        self.grid = grid
        self.folderRows = folderRows
        let columns = CGFloat(grid.columns)
        let width = size.width - insets.left - insets.right
        let height = size.height - max(0, insets.bottom - 60)
        // On the standard grid, the search field and page dots are centered
        // on the display. Only the icon grid shifts around a side Dock.
        let classic = grid == .standard && folderRows == 0 && width >= 950 && height >= 740
        let insetCorrection = classic ? min(2, insets.right / 2) - min(2, insets.left / 2) : 0
        centerX = (insets.left + width / 2 + insetCorrection).rounded()
        let searchHeight: CGFloat = height < 740 ? 23 : 25
        let searchWidth = min(width * 0.66, 250)
        let searchCenter = classic ? max(insets.top, 25) + searchHeight / 2
            : max(insets.top + 21, min(78, (height * 0.071).rounded()))
        search = CGRect(x: (classic ? size.width / 2 : centerX) - searchWidth / 2,
                        y: searchCenter - searchHeight / 2,
                        width: searchWidth, height: searchHeight)
        let bottom = size.height - max(58, height * (classic ? 0.054 : 0.057)) - insets.bottom
        let first = max(height * (classic ? 0.132 : 0.157), search.maxY + min(68, height * 0.069))
        let dy = (bottom - first) / (CGFloat(grid.rows) - (classic ? 0.25 : 0.16))
        pitchY = dy.rounded(.down)
        let span = classic ? min(size.width * 0.8, width * 0.86) : width * (width < 950 ? 0.94 : 0.80)
        pitchX = min(span / columns, height * 0.219).rounded(.down)
        icon = max(22, min(128, pitchX * 0.79, dy * (classic ? 0.70 : 0.655),
                           dy - 25, 2 * (first - search.maxY - 6))).rounded()
        text = max(10, min(13, pitchX / 8.8))
        if folderRows > 0 {
            let w = min(width - 26, columns * pitchX + 32)
            let h = pitchY * CGFloat(folderRows) + (folderPaged ? 48 : 28)
            let y = ((height - h - max(0, min(insets.bottom, 60))) / 2 + 18).rounded()
            folderBox = CGRect(x: centerX - w / 2, y: y, width: w, height: h)
            firstY = (y + 14 + pitchY / 2 - text * 0.76).rounded()
            dotsY = folderBox.maxY - 21
        } else {
            folderBox = .zero
            firstY = first.rounded()
            dotsY = bottom.rounded()
        }
    }

    func center(_ index: Int) -> CGPoint {
        let column = CGFloat(index % grid.columns) - CGFloat(grid.columns - 1) / 2
        return CGPoint(x: centerX + column * pitchX, y: firstY + CGFloat(index / grid.columns) * pitchY)
    }

    func tile(_ index: Int) -> CGRect {
        let p = center(index)
        let w = max(26, min(200, pitchX - 6))
        return CGRect(x: p.x - (w / 2).rounded(), y: p.y - (icon / 2).rounded() - 5,
                      width: w, height: icon + text + 13)
    }

    func hit(_ point: CGPoint, count: Int) -> Int? {
        for i in 0..<count {
            let p = center(i)
            if abs(point.x - p.x) < icon * 0.49,
               point.y >= p.y - icon * 0.48, point.y < p.y + icon / 2 + text + 5 { return i }
        }
        return nil
    }

    func insertion(_ point: CGPoint, count: Int, keeping gap: Int? = nil) -> Int {
        var row = Int(((point.y - firstY) / pitchY).rounded())
        if folderRows > 0 { row = min(folderRows - 1, max(0, row)) }
        if let gap, (0...count).contains(gap) {
            // The folder's padding isn't a row. Keep the last slot while
            // crossing the rim or the narrow strip between two rows.
            let rowY = firstY + CGFloat(row) * pitchY
            guard abs(point.y - rowY) <= min(pitchY * 0.46, icon / 2 + text + 4),
                  point.x >= center(0).x - pitchX * 0.44,
                  point.x <= center(grid.columns - 1).x + pitchX * 0.44 else { return gap }
            // An open slot remains a target as the pointer crosses its center.
            let slot = center(gap)
            if abs(point.x - slot.x) < pitchX * 0.44, slot.y == rowY { return gap }
        }
        let col = Int(((point.x - center(0).x) / pitchX).rounded(.up))
        return max(0, min(count, row * grid.columns + max(0, min(grid.columns, col))))
    }
}
