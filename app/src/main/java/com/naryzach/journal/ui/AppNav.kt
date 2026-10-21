package com.naryzach.journal.ui

import android.net.Uri
import androidx.compose.animation.AnimatedContentTransitionScope
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Insights
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ScaffoldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.naryzach.journal.Incoming
import com.naryzach.journal.ui.calendar.CalendarScreen
import com.naryzach.journal.ui.components.container
import com.naryzach.journal.ui.editor.EditorScreen
import com.naryzach.journal.ui.editor.EditorViewModel
import com.naryzach.journal.ui.entry.EntryScreen
import com.naryzach.journal.ui.entry.PhotoViewer
import com.naryzach.journal.ui.insights.InsightsScreen
import com.naryzach.journal.ui.more.AboutScreen
import com.naryzach.journal.ui.more.AppearanceScreen
import com.naryzach.journal.ui.more.BackupScreen
import com.naryzach.journal.ui.more.DataScreen
import com.naryzach.journal.ui.more.JournalsScreen
import com.naryzach.journal.ui.more.MoreScreen
import com.naryzach.journal.ui.more.ReminderScreen
import com.naryzach.journal.ui.more.SecurityScreen
import com.naryzach.journal.ui.more.PeopleScreen
import com.naryzach.journal.ui.more.PersonFilterScreen
import com.naryzach.journal.ui.more.TagEntriesScreen
import com.naryzach.journal.ui.more.TagsScreen
import com.naryzach.journal.ui.more.TemplatesScreen
import com.naryzach.journal.ui.more.TrashScreen
import com.naryzach.journal.ui.timeline.TimelineScreen
import androidx.compose.material.icons.filled.CheckCircle
import com.naryzach.journal.ui.habits.HabitsScreen

private enum class Tab(val route: String, val label: String, val icon: ImageVector) {
    TIMELINE("timeline", "Journal", Icons.AutoMirrored.Filled.MenuBook),
    CALENDAR("calendar", "Calendar", Icons.Filled.CalendarMonth),
    HABITS("habits", "Habits", Icons.Filled.CheckCircle),
    INSIGHTS("insights", "Insights", Icons.Filled.Insights),
    MORE("more", "More", Icons.Filled.MoreHoriz),
}

private const val ENTRY = "entry/{id}"
private const val EDIT = "edit/{id}?journal={journal}&day={day}&prompt={prompt}&template={template}&shared={shared}"
private const val PHOTOS = "photos/{id}/{index}"
private const val TAG = "tag/{tag}"
private const val PERSON = "person/{person}"

private fun NavHostController.openEntry(id: String) = navigate("entry/${Uri.encode(id)}")
private fun NavHostController.openTag(tag: String) = navigate("tag/${Uri.encode(tag)}")
private fun NavHostController.openPerson(person: String) = navigate("person/${Uri.encode(person)}")

private fun NavHostController.editEntry(id: String) = navigate("edit/${Uri.encode(id)}") { launchSingleTop = true }

/** A fresh entry, optionally in a given journal / on a given day / starting from a prompt or template. */
private fun NavHostController.newEntry(journal: String? = null, day: Long? = null, prompt: String? = null, template: String? = null, shared: Boolean = false) {
    val q = buildList {
        journal?.let { add("journal=${Uri.encode(it)}") }
        day?.let { add("day=$it") }
        prompt?.let { add("prompt=${Uri.encode(it)}") }
        template?.let { add("template=${Uri.encode(it)}") }
        if (shared) add("shared=true")
    }
    navigate("edit/${EditorViewModel.NEW}" + if (q.isEmpty()) "" else "?" + q.joinToString("&")) { launchSingleTop = true }
}

@Composable
fun AppNav() {
    val c = container()
    val nav = rememberNavController()
    val backStack by nav.currentBackStackEntryAsState()
    val route = backStack?.destination?.route
    val showBar = Tab.entries.any { it.route == route }
    val incoming by c.incoming.collectAsStateWithLifecycle()

    // a shortcut, a reminder tap, or something shared from another app opens the editor or habits
    LaunchedEffect(incoming) {
        when (incoming) {
            Incoming.NewEntry -> { c.incoming.value = null; nav.newEntry() }
            is Incoming.Share -> nav.newEntry(shared = true) // the editor takes the shared content and clears it
            is Incoming.OpenHabit -> {
                c.incoming.value = null
                nav.navigate(Tab.HABITS.route) {
                    popUpTo(nav.graph.findStartDestination().id) { saveState = true }
                    launchSingleTop = true
                    restoreState = true
                }
            }
            null -> {}
        }
    }

    Scaffold(
        // the photo viewer draws under the system bars; every other screen respects them
        contentWindowInsets = if (route?.startsWith("photos/") == true) WindowInsets(0, 0, 0, 0) else ScaffoldDefaults.contentWindowInsets,
        bottomBar = {
            if (showBar) NavigationBar {
                Tab.entries.forEach { tab ->
                    NavigationBarItem(
                        selected = route == tab.route,
                        onClick = {
                            if (route != tab.route) {
                                nav.navigate(tab.route) {
                                    popUpTo(nav.graph.findStartDestination().id) { saveState = true }
                                    launchSingleTop = true
                                    restoreState = true
                                }
                            }
                        },
                        icon = { Icon(tab.icon, null) },
                        label = { Text(tab.label) },
                    )
                }
            }
        },
    ) { padding ->
        val tabRoutes = remember { Tab.entries.map { it.route }.toSet() }

        NavHost(
            navController = nav,
            startDestination = Tab.TIMELINE.route,
            modifier = Modifier
                .padding(padding)
                .consumeWindowInsets(padding),
            enterTransition = {
                val fromTab = initialState.destination.route in tabRoutes
                val toTab = targetState.destination.route in tabRoutes
                if (fromTab && toTab) {
                    fadeIn(animationSpec = tween(90))
                } else {
                    slideIntoContainer(
                        AnimatedContentTransitionScope.SlideDirection.Start,
                        animationSpec = tween(200, easing = FastOutSlowInEasing),
                    ) + fadeIn(animationSpec = tween(150))
                }
            },
            exitTransition = {
                val fromTab = initialState.destination.route in tabRoutes
                val toTab = targetState.destination.route in tabRoutes
                if (fromTab && toTab) {
                    fadeOut(animationSpec = tween(70))
                } else {
                    slideOutOfContainer(
                        AnimatedContentTransitionScope.SlideDirection.Start,
                        animationSpec = tween(200, easing = FastOutSlowInEasing),
                    ) + fadeOut(animationSpec = tween(150))
                }
            },
            popEnterTransition = {
                val fromTab = initialState.destination.route in tabRoutes
                val toTab = targetState.destination.route in tabRoutes
                if (fromTab && toTab) {
                    fadeIn(animationSpec = tween(90))
                } else {
                    slideIntoContainer(
                        AnimatedContentTransitionScope.SlideDirection.End,
                        animationSpec = tween(200, easing = FastOutSlowInEasing),
                    ) + fadeIn(animationSpec = tween(150))
                }
            },
            popExitTransition = {
                val fromTab = initialState.destination.route in tabRoutes
                val toTab = targetState.destination.route in tabRoutes
                if (fromTab && toTab) {
                    fadeOut(animationSpec = tween(70))
                } else {
                    slideOutOfContainer(
                        AnimatedContentTransitionScope.SlideDirection.End,
                        animationSpec = tween(200, easing = FastOutSlowInEasing),
                    ) + fadeOut(animationSpec = tween(150))
                }
            },
        ) {
            composable(Tab.TIMELINE.route) {
                TimelineScreen(
                    onOpenEntry = nav::openEntry,
                    onNewEntry = { journal -> nav.newEntry(journal = journal) },
                    onNewEntryWithPrompt = { prompt, journal -> nav.newEntry(journal = journal, prompt = prompt) },
                    onOpenBackup = { nav.navigate("settings/backup") },
                )
            }
            composable(Tab.CALENDAR.route) { CalendarScreen(onOpenEntry = nav::openEntry, onWriteForDay = { day -> nav.newEntry(day = day) }) }
            composable(Tab.HABITS.route) { HabitsScreen() }
            composable(Tab.INSIGHTS.route) { InsightsScreen(onOpenTag = nav::openTag) }
            composable(Tab.MORE.route) { MoreScreen(nav = { nav.navigate(it) }) }

            composable(ENTRY, arguments = listOf(navArgument("id") { type = NavType.StringType })) { entry ->
                val id = Uri.decode(entry.arguments?.getString("id").orEmpty())
                EntryScreen(
                    id, onBack = { nav.popBackStack() }, onEdit = nav::editEntry,
                    onOpenPhoto = { e, i -> nav.navigate("photos/${Uri.encode(e)}/$i") },
                    onOpenTag = nav::openTag, onOpenPerson = nav::openPerson, onOpenEntry = nav::openEntry,
                )
            }
            composable(
                EDIT,
                arguments = listOf(
                    navArgument("id") { type = NavType.StringType },
                    navArgument("journal") { type = NavType.StringType; nullable = true; defaultValue = null },
                    navArgument("day") { type = NavType.LongType; defaultValue = Long.MIN_VALUE },
                    navArgument("prompt") { type = NavType.StringType; nullable = true; defaultValue = null },
                    navArgument("template") { type = NavType.StringType; nullable = true; defaultValue = null },
                    navArgument("shared") { type = NavType.BoolType; defaultValue = false },
                ),
            ) { entry ->
                val a = entry.arguments
                EditorScreen(
                    entryId = Uri.decode(a?.getString("id").orEmpty()),
                    journalHint = a?.getString("journal"),
                    dayHint = a?.getLong("day")?.takeIf { it != Long.MIN_VALUE },
                    promptHint = a?.getString("prompt"),
                    templateId = a?.getString("template"),
                    shared = a?.getBoolean("shared") == true,
                    onClose = { nav.popBackStack() },
                )
            }
            composable(PHOTOS, arguments = listOf(navArgument("id") { type = NavType.StringType }, navArgument("index") { type = NavType.IntType })) { entry ->
                PhotoViewer(Uri.decode(entry.arguments?.getString("id").orEmpty()), entry.arguments?.getInt("index") ?: 0, onBack = { nav.popBackStack() })
            }
            composable(TAG, arguments = listOf(navArgument("tag") { type = NavType.StringType })) { entry ->
                TagEntriesScreen(Uri.decode(entry.arguments?.getString("tag").orEmpty()), onBack = { nav.popBackStack() }, onOpenEntry = nav::openEntry)
            }
            composable(PERSON, arguments = listOf(navArgument("person") { type = NavType.StringType })) { entry ->
                PersonFilterScreen(Uri.decode(entry.arguments?.getString("person").orEmpty()), onBack = { nav.popBackStack() }, onOpenEntry = nav::openEntry)
            }

            composable("settings/journals") { JournalsScreen(onBack = { nav.popBackStack() }) }
            composable("settings/people") { PeopleScreen(onBack = { nav.popBackStack() }, onOpenPerson = nav::openPerson) }
            composable("settings/tags") { TagsScreen(onBack = { nav.popBackStack() }, onOpenTag = nav::openTag) }
            composable("settings/templates") { TemplatesScreen(onBack = { nav.popBackStack() }, onUse = { id -> nav.newEntry(template = id) }) }
            composable("settings/reminder") { ReminderScreen(onBack = { nav.popBackStack() }) }
            composable("settings/security") { SecurityScreen(onBack = { nav.popBackStack() }) }
            composable("settings/backup") { BackupScreen(onBack = { nav.popBackStack() }) }
            composable("settings/data") { DataScreen(onBack = { nav.popBackStack() }) }
            composable("settings/appearance") { AppearanceScreen(onBack = { nav.popBackStack() }) }
            composable("settings/about") { AboutScreen(onBack = { nav.popBackStack() }) }
            composable("trash") { TrashScreen(onBack = { nav.popBackStack() }, onOpenEntry = nav::openEntry) }
        }
    }
}
