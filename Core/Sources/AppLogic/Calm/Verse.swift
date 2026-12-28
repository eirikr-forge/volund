/// A short verse that opens Calm, from the King James Version and never changed. Checked word for word against two
/// texts of it.
public struct Verse: Hashable, Sendable, Identifiable {
    /// "genesis-2-7", also the name of its recording. Never changes: the app remembers which ones were read.
    public let id: String
    /// "Genesis 2:7".
    public let place: String
    public let text: String

    /// All about breath, rest and strength. The first is the one Calm began with.
    public static let all: [Verse] = [
        Verse(
            id: "genesis-2-7", place: "Genesis 2:7",
            text: "And the LORD God formed man of the dust of the ground, and breathed into his nostrils the breath of life; and man became a living soul."),
        Verse(id: "job-33-4", place: "Job 33:4", text: "The Spirit of God hath made me, and the breath of the Almighty hath given me life."),
        Verse(
            id: "psalm-23-2", place: "Psalm 23:2-3",
            text: "He maketh me to lie down in green pastures: he leadeth me beside the still waters. He restoreth my soul."),
        Verse(id: "psalm-46-10", place: "Psalm 46:10", text: "Be still, and know that I am God."),
        Verse(id: "psalm-150-6", place: "Psalm 150:6", text: "Let every thing that hath breath praise the LORD. Praise ye the LORD."),
        Verse(
            id: "isaiah-26-3", place: "Isaiah 26:3",
            text: "Thou wilt keep him in perfect peace, whose mind is stayed on thee: because he trusteth in thee."),
        Verse(
            id: "isaiah-40-31", place: "Isaiah 40:31",
            text: "But they that wait upon the LORD shall renew their strength; they shall mount up with wings as eagles; "
                + "they shall run, and not be weary; and they shall walk, and not faint."),
        Verse(
            id: "matthew-11-28", place: "Matthew 11:28",
            text: "Come unto me, all ye that labour and are heavy laden, and I will give you rest."),
        Verse(id: "john-14-27", place: "John 14:27", text: "Peace I leave with you, my peace I give unto you."),
        Verse(
            id: "philippians-4-7", place: "Philippians 4:7",
            text: "And the peace of God, which passeth all understanding, shall keep your hearts and minds through Christ Jesus."),
    ]

    /// A different one each time until all have been read, then the same way round again.
    public static func next(after read: [String]) -> Verse {
        // How often each was read decides, so a verse added later simply has its turn first.
        let times = read.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return all.enumerated().min { (times[$0.element.id, default: 0], $0.offset) < (times[$1.element.id, default: 0], $1.offset) }!.element
    }
}
