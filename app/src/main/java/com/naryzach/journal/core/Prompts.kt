package com.naryzach.journal.core

import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Writing prompts for when the page is blank. One is picked per day so the home screen's suggestion is stable. */
object Prompts {
    val all: List<String> = listOf(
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
    )

    fun forDay(epochDay: Long): String = all[Math.floorMod(epochDay, all.size.toLong()).toInt()]

    /** A different prompt each time, never the one the person is already looking at. */
    fun random(not: String? = null, rnd: java.util.Random = java.util.Random()): String {
        val options = all.filter { it != not }
        return options[rnd.nextInt(options.size)]
    }
}

data class EntryTemplate(
    val id: String,
    val name: String,
    val title: String,
    val body: String,
    val tags: List<String> = emptyList(),
    val builtIn: Boolean = false,
)

object Templates {
    val builtIn: List<EntryTemplate> = listOf(
        EntryTemplate(
            "builtin-daily", "Daily reflection", "{weekday}",
            "## Highlights\n- \n\n## Challenges\n- \n\n## What I learned\n\n\n## Tomorrow\n- [ ] ",
            builtIn = true,
        ),
        EntryTemplate(
            "builtin-gratitude", "Gratitude", "Gratitude",
            "Three things I'm grateful for today:\n\n1. \n2. \n3. \n\nWhy they matter:\n",
            listOf("gratitude"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-morning", "Morning check-in", "Morning, {date}",
            "**Mood:** \n**Energy (1-5):** \n**Slept:** \n\n## Today's intention\n\n\n## Top three\n- [ ] \n- [ ] \n- [ ] ",
            listOf("morning"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-evening", "Evening review", "Evening, {date}",
            "## What went well\n- \n\n## What didn't\n- \n\n## One thing to do differently\n\n\n## Grateful for\n- ",
            listOf("evening"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-weekly", "Weekly review", "Week of {date}",
            "## Wins\n- \n\n## Challenges\n- \n\n## What I learned\n\n\n## Next week\n- [ ] \n- [ ] \n- [ ] ",
            listOf("weekly-review"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-dream", "Dream log", "Dream, {date}",
            "**Where:** \n**Who was there:** \n**How it felt:** \n\n## What happened\n\n\n## What it might mean\n",
            listOf("dream"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-decision", "Decision", "Decision: ",
            "## The decision\n\n\n## Options\n| | Pros | Cons |\n|---|---|---|\n\n## Pros of choosing\n- \n\n## Cons\n- \n\n## Gut feeling\n\n\n## Decision\n",
            listOf("decision"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-travel", "Travel day", "{weekday} on the road",
            "**Where:** \n**Weather:** \n\n## Highlights\n- \n\n## Food\n- \n\n## People\n- \n\n## To remember\n",
            listOf("travel"), builtIn = true,
        ),
        EntryTemplate(
            "builtin-brain", "Brain dump", "Brain dump",
            "Write everything, unsorted. Sort it later.\n\n",
            listOf("brain-dump"), builtIn = true,
        ),
    )

    /** Replaces {date}, {weekday}, {time} and {year} in a template's text. */
    fun fill(text: String, at: LocalDateTime = LocalDateTime.now(), locale: Locale = Locale.getDefault()): String =
        text.replace("{date}", at.toLocalDate().format(DateTimeFormatter.ofPattern("MMM d, yyyy", locale)))
            .replace("{weekday}", at.toLocalDate().format(DateTimeFormatter.ofPattern("EEEE", locale)))
            .replace("{time}", at.format(DateTimeFormatter.ofPattern("h:mm a", locale)))
            .replace("{year}", at.year.toString())

    fun fillDate(text: String, date: LocalDate): String = fill(text, date.atTime(LocalDateTime.now().toLocalTime()))
}

/** Tag names are lowercase, hyphenated, and short; this is the one place that rule lives. */
object TagNames {
    fun normalize(raw: String): String =
        raw.trim().removePrefix("#").trim().lowercase()
            .replace(Regex("\\s+"), "-")
            .replace(Regex("[,;]"), "")
            .take(40).trim('-')

    fun parse(raw: String): List<String> = raw.split(',', ';', '\n').map(::normalize).filter { it.isNotEmpty() }.distinct()
}
