package app.floodedstream.phone

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.LiveTv
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.floodedstream.AppViewModel
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.VodActions
import app.floodedstream.VodState
import app.floodedstream.core.VodKind
import app.floodedstream.data.SourceSettings
import app.floodedstream.ui.Brand
import app.floodedstream.ui.CategoryMenu
import app.floodedstream.ui.FloatingTabBar
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.hiddenCategories
import app.floodedstream.ui.TabItem
import app.floodedstream.ui.rememberNow
import java.time.Instant

enum class Tab(val item: TabItem) {
    Home(TabItem("Home", Icons.Outlined.Home)),
    Live(TabItem("Live TV", Icons.Outlined.LiveTv)),
    Series(TabItem("Series", Icons.Outlined.Tv)),
    Movies(TabItem("Movies", Icons.Outlined.Movie)),
}

/** Screens pushed over the tabs. */
sealed interface Route {
    data class Guide(val category: String) : Route
    data class VodGrid(val kind: VodKind, val categoryId: String?, val title: String) : Route
    data class Search(val query: String = "") : Route
    data object Settings : Route
}

/** Everything a screen needs besides its data: actions, navigation and layout size. */
class PhoneContext(
    val live: LiveActions,
    val vod: VodActions,
    val push: (Route) -> Unit,
    val pop: () -> Unit,
    val selectTab: (Tab) -> Unit,
    /** Tablet-sized width: bigger cards, more columns. */
    val wide: Boolean,
    /** Opens the menu for a live TV category: hide it, or move it to another section. */
    val categoryMenu: (String) -> Unit,
) {
    val posterWidth: Dp get() = if (wide) 170.dp else 146.dp
    val cardWidth: Dp get() = if (wide) 340.dp else 262.dp
    val columns: Int get() = if (wide) 4 else 2
}

/** Phones and tablets. */
@Composable
fun PhoneApp(vm: AppViewModel) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val vod by vm.vod.collectAsStateWithLifecycle()
    val now by rememberNow()
    PhoneShell(state, vod, settings, now, vm, vm)
}

/** Stateless entry point, so screenshot tests can render any state. */
@Composable
fun PhoneShell(
    state: LiveState,
    vod: VodState,
    settings: SourceSettings?,
    now: Instant,
    live: LiveActions,
    vodActions: VodActions,
    initialTab: Tab = Tab.Home,
    initialRoute: Route? = null,
) {
    var tab by rememberSaveable { mutableStateOf(initialTab) }
    val routes = remember { mutableStateListOf<Route>().apply { initialRoute?.let(::add) } }
    var menu by remember { mutableStateOf<String?>(null) }
    val tabs = if (vod.available) Tab.entries else listOf(Tab.Home, Tab.Live)

    // "Settings" buttons elsewhere (e.g. on a load error) ask the view model; here that opens the Settings screen.
    LaunchedEffect(state.showSetup, settings?.isConfigured) {
        if (state.showSetup && settings?.isConfigured == true) {
            if (routes.lastOrNull() != Route.Settings) routes.add(Route.Settings)
            live.openSetup(false)
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(Brand.Bg)) {
        val ctx = PhoneContext(
            live, vodActions,
            push = { routes.add(it) },
            pop = { if (routes.isNotEmpty()) routes.removeAt(routes.lastIndex) },
            selectTab = { routes.clear(); tab = it },
            wide = maxWidth >= 600.dp,
            categoryMenu = { menu = it },
        )
        when {
            settings == null -> CircularProgressIndicator(Modifier.align(Alignment.Center), color = Brand.Secondary)
            !settings.isConfigured -> SetupScreen(settings, live::saveSettings, onCancel = null, modifier = Modifier.fillMaxSize().statusBarsPadding())
            else -> {
                BackHandler(enabled = routes.isEmpty() && tab != Tab.Home) { tab = Tab.Home }
                Box(Modifier.fillMaxSize()) {
                    when (tab) {
                        Tab.Home -> HomeScreen(state, vod, now, ctx)
                        Tab.Live -> LiveTvScreen(state, now, ctx)
                        Tab.Series -> VodHomeScreen(VodKind.Series, vod, ctx)
                        Tab.Movies -> VodHomeScreen(VodKind.Movie, vod, ctx)
                    }
                    FloatingTabBar(tabs.map { it.item }, tabs.indexOf(tab), { tab = tabs[it] }, Modifier.align(Alignment.BottomCenter))
                }

                routes.lastOrNull()?.let { route ->
                    BackHandler { ctx.pop() }
                    Box(Modifier.fillMaxSize().background(Brand.Bg)) {
                        when (route) {
                            is Route.Guide -> GuideScreen(state, now, route.category, ctx)
                            is Route.VodGrid -> VodGridScreen(route, vod, ctx)
                            is Route.Search -> SearchScreen(state, vod, now, ctx, route.query)
                            Route.Settings -> SetupScreen(
                                settings,
                                onSave = { live.saveSettings(it); ctx.pop() },
                                onCancel = { ctx.pop() },
                                modifier = Modifier.fillMaxSize().statusBarsPadding(),
                                hidden = hiddenCategories(state, vod, ctx.live, ctx.vod),
                            )
                        }
                    }
                }

                menu?.let { CategoryMenu(state.catalog, it, live) { menu = null } }
                vod.details?.let { DetailsScreen(it, vod, ctx) }
                if (state.playing != null) PlayerScreen(state, now, live)
                if (state.multiview != null) MultiviewScreen(state, now, live, ctx.wide)
                vod.playback?.let { VodPlayerScreen(it, vodActions) }
            }
        }
    }
}
