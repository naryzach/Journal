import Foundation

/// Writing prompts (75 prompts matching Android `Prompts.kt`).
public enum Prompts {
    public static let all: [String] = [
        "What is one thing that went better than you expected today?",
        "Describe a moment today you'd like to remember in ten years.",
        "What is taking up the most space in your head right now, and why?",
        "Who made your day a little easier lately? What did they do?",
        "What would you tell yourself a year ago?",
        "What are you avoiding, and what is the smallest step toward it?",
        "Write about a smell, sound, or taste that took you somewhere else today.",
        "What did you learn this week that you didn't know before?",
        "What are three things you're grateful for right now, and why those three?",
        "Describe your perfect ordinary day.",
        "What is something you changed your mind about recently?",
        "What drained your energy today? What gave you some back?",
        "If today had a title, what would it be?",
        "Write about a place you feel most like yourself.",
        "What are you looking forward to in the next month?",
        "What is a small habit that has made a big difference to you?",
        "Describe a conversation that stuck with you.",
        "What would you do with an entire free day, no obligations?",
        "What are you proud of that nobody has noticed?",
        "What is one thing you wish you'd said today?",
        "Write about someone you miss.",
        "What does rest look like for you, and when did you last get it?",
        "What fear is bigger in your head than in real life?",
        "List ten things that made you smile this month.",
        "What is a decision you're putting off? What do you already know about it?",
        "How did you take care of yourself today?",
        "Describe your morning, slowly, as if for someone who has never had one.",
        "What is the best advice you've been given, and have you followed it?",
        "What do you want more of in your life? Less of?",
        "Write about a mistake that taught you something.",
        "What is a memory from childhood that you can still feel?",
        "What did you notice today that you usually walk past?",
        "How are you really doing? Not the polite answer.",
        "What would make tomorrow a good day?",
        "Which of your values did you act on today? Which did you ignore?",
        "Write a letter to your future self, six months from now.",
        "What is something you're curious about at the moment?",
        "Describe the people you spent time with today. What did you notice about them?",
        "What are you tolerating that you shouldn't be?",
        "What was the hardest part of today, and how did you get through it?",
        "What is one thing you can let go of?",
        "Write about a time you felt brave.",
        "What does a good friend look like to you? Are you one?",
        "What have you been telling yourself you can't do? Is it true?",
        "What song fits your mood today, and why?",
        "Describe the weather and how it changed your day.",
        "What is something small you did for someone else lately?",
        "If you could ask your future self one question, what would it be?",
        "What did you eat today that you really enjoyed?",
        "Write about something you're nervous about and what you can control.",
        "What are you building, even slowly?",
        "What would you do differently if nobody were watching?",
        "What is one belief you hold that you've never questioned?",
        "Write about the last time you laughed until it hurt.",
        "How has this season of your life changed you?",
        "What would you like to be remembered for?",
        "What does your ideal week look like? How far is it from this one?",
        "What gave you energy today? How can you make room for more of it?",
        "Describe your room right now, and what it says about you.",
        "What did you do today that your past self would be surprised by?",
        "What are you holding on to that no longer fits?",
        "Write down three wins from this week, however small.",
        "What do you need to hear right now?",
        "Who would you like to reconnect with, and what's stopping you?",
        "What is a goal you set that still matters? What is one that doesn't anymore?",
        "Describe a perfect evening at home.",
        "What are you learning to accept?",
        "When did you feel most like yourself this week?",
        "What question keeps coming back to you?",
        "Write about an ordinary object that matters to you.",
        "What is going well that you're not giving yourself credit for?",
        "What would you try if you knew you couldn't fail?",
        "Write about the best meal you've ever had and who you shared it with.",
        "What is your body telling you today?",
        "How did you spend your time today, and does it match what you care about?",
    ]

    public static func forDay(_ epochDay: Int64) -> String {
        let count = Int64(all.count)
        let idx = Int(((epochDay % count) + count) % count)
        return all[idx]
    }

    public static func random(not current: String? = nil) -> String {
        let options = all.filter { $0 != current }
        return options.randomElement() ?? all[0]
    }
}

/// Built-in templates & variable substitution (`{date}`, `{weekday}`, `{time}`, `{year}`).
public enum Templates {
    public static let builtIn: [JournalTemplate] = [
        JournalTemplate(
            id: "builtin-daily",
            name: "Daily reflection",
            title: "{weekday}",
            body: "## Highlights\n- \n\n## Challenges\n- \n\n## What I learned\n\n\n## Tomorrow\n- [ ] ",
            tags: [],
            sortOrder: 0,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-gratitude",
            name: "Gratitude",
            title: "Gratitude",
            body: "Three things I'm grateful for today:\n\n1. \n2. \n3. \n\nWhy they matter:\n",
            tags: ["gratitude"],
            sortOrder: 1,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-morning",
            name: "Morning check-in",
            title: "Morning, {date}",
            body: "**Mood:** \n**Energy (1-5):** \n**Slept:** \n\n## Today's intention\n\n\n## Top three\n- [ ] \n- [ ] \n- [ ] ",
            tags: ["morning"],
            sortOrder: 2,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-evening",
            name: "Evening review",
            title: "Evening, {date}",
            body: "## What went well\n- \n\n## What didn't\n- \n\n## One thing to do differently\n\n\n## Grateful for\n- ",
            tags: ["evening"],
            sortOrder: 3,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-weekly",
            name: "Weekly review",
            title: "Week of {date}",
            body: "## Wins\n- \n\n## Challenges\n- \n\n## What I learned\n\n\n## Next week\n- [ ] \n- [ ] \n- [ ] ",
            tags: ["weekly-review"],
            sortOrder: 4,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-dream",
            name: "Dream log",
            title: "Dream, {date}",
            body: "**Where:** \n**Who was there:** \n**How it felt:** \n\n## What happened\n\n\n## What it might mean\n",
            tags: ["dream"],
            sortOrder: 5,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-decision",
            name: "Decision",
            title: "Decision: ",
            body: "## The decision\n\n\n## Options\n| | Pros | Cons |\n|---|---|---|\n\n## Pros of choosing\n- \n\n## Cons\n- \n\n## Gut feeling\n\n\n## Decision\n",
            tags: ["decision"],
            sortOrder: 6,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-travel",
            name: "Travel day",
            title: "{weekday} on the road",
            body: "**Where:** \n**Weather:** \n\n## Highlights\n- \n\n## Food\n- \n\n## People\n- \n\n## To remember\n",
            tags: ["travel"],
            sortOrder: 7,
            builtIn: true
        ),
        JournalTemplate(
            id: "builtin-brain",
            name: "Brain dump",
            title: "Brain dump",
            body: "Write everything, unsorted. Sort it later.\n\n",
            tags: ["brain-dump"],
            sortOrder: 8,
            builtIn: true
        ),
    ]

    /// Replaces `{date}`, `{weekday}`, `{time}` and `{year}` in a template's text.
    public static func fill(_ text: String, at date: Date = Date(), timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        let dateFmt = DateFormatter()
        dateFmt.locale = locale
        dateFmt.timeZone = timeZone
        dateFmt.dateFormat = "MMM d, yyyy"

        let weekdayFmt = DateFormatter()
        weekdayFmt.locale = locale
        weekdayFmt.timeZone = timeZone
        weekdayFmt.dateFormat = "EEEE"

        let timeFmt = DateFormatter()
        timeFmt.locale = locale
        timeFmt.timeZone = timeZone
        timeFmt.dateFormat = "h:mm a"

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let year = cal.component(.year, from: date)

        return text
            .replacingOccurrences(of: "{date}", with: dateFmt.string(from: date))
            .replacingOccurrences(of: "{weekday}", with: weekdayFmt.string(from: date))
            .replacingOccurrences(of: "{time}", with: timeFmt.string(from: date))
            .replacingOccurrences(of: "{year}", with: "\(year)")
    }
}

/// Tag & person name normalization matching Android `TagNames`.
public enum TagNames {
    public static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s = String(s.dropFirst()) }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s = s.replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
        s = s.replacingOccurrences(of: "[,;]", with: "", options: .regularExpression)
        s = String(s.prefix(40))
        while s.hasPrefix("-") { s.removeFirst() }
        while s.hasSuffix("-") { s.removeLast() }
        return s
    }

    public static func parse(_ raw: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for piece in raw.components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
            let n = normalize(piece)
            if !n.isEmpty && seen.insert(n).inserted {
                out.append(n)
            }
        }
        return out
    }

    /// Parses comma/semicolon/newline-separated person names preserving capitalization.
    public static func parsePeople(_ raw: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for piece in raw.components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
            var s = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("@") { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
            s = String(s.prefix(40))
            let key = s.lowercased()
            if !s.isEmpty && seen.insert(key).inserted {
                out.append(s)
            }
        }
        return out
    }
}
