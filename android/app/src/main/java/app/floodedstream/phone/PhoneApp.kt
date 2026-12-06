package app.floodedstream.phone

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.LiveTv
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.floodedstream.AppViewModel
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.data.SourceSettings
import app.floodedstream.ui.Brand
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.Type
import app.floodedstream.ui.rememberNow
import java.time.Instant

enum class Tab(val label: String, val icon: ImageVector) {
    Home("Home", Icons.Rounded.Home),
    Live("Live TV", Icons.Rounded.LiveTv),
    Search("Search", Icons.Rounded.Search),
    Settings("Settings", Icons.Rounded.Settings),
}

/** Phones and tablets. */
@Composable
fun PhoneApp(vm: AppViewModel) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val now by rememberNow()
    PhoneShell(state, settings, now, vm)
}

/** Stateless entry point, so screenshot tests can render any state. */
@Composable
fun PhoneShell(state: LiveState, settings: SourceSettings?, now: Instant, actions: LiveActions, initialTab: Tab = Tab.Home) {
    var tab by rememberSaveable { mutableStateOf(initialTab) }

    // "Settings" buttons elsewhere (e.g. on a load error) ask the view model; here that means the Settings tab.
    LaunchedEffect(state.showSetup, settings?.isConfigured) {
        if (state.showSetup && settings?.isConfigured == true) {
            tab = Tab.Settings
            actions.openSetup(false)
        }
    }

    Box(Modifier.fillMaxSize().background(Brand.Bg)) {
        when {
            settings == null -> CircularProgressIndicator(Modifier.align(Alignment.Center), color = Brand.Secondary)
            !settings.isConfigured -> SetupScreen(
                initial = settings,
                onSave = actions::saveSettings,
                onCancel = null,
                modifier = Modifier.fillMaxSize().statusBarsPadding(),
            )
            state.playing != null -> PlayerScreen(state, now, actions)
            else -> BoxWithConstraints {
                if (maxWidth >= 720.dp) {
                    TabletLayout(state, settings, now, actions)
                } else {
                    PhoneTabs(tab, onTab = { tab = it }, state, settings, now, actions)
                }
            }
        }
    }
}

@Composable
private fun PhoneTabs(tab: Tab, onTab: (Tab) -> Unit, state: LiveState, settings: SourceSettings, now: Instant, actions: LiveActions) {
    BackHandler(enabled = tab != Tab.Home) { onTab(Tab.Home) }

    Box(Modifier.fillMaxSize()) {
        val contentPadding = Modifier.fillMaxSize()
        when (tab) {
            Tab.Home -> HomeScreen(state, now, actions, onSeeAll = { id -> actions.openCategory(id); onTab(Tab.Live) }, modifier = contentPadding)
            Tab.Live -> LiveTvScreen(state, now, actions, modifier = contentPadding)
            Tab.Search -> SearchScreen(state, now, actions, modifier = contentPadding)
            Tab.Settings -> SetupScreen(
                initial = settings,
                onSave = { actions.saveSettings(it); onTab(Tab.Live) },
                onCancel = null,
                modifier = contentPadding.statusBarsPadding().padding(bottom = TabBarHeight),
            )
        }
        TabBar(tab, onTab, Modifier.align(Alignment.BottomCenter))
    }
}

val TabBarHeight = 56.dp

/** Frosted bottom tab bar: icon over label, accent for the current tab. */
@Composable
private fun TabBar(current: Tab, onTab: (Tab) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().background(Brand.BarGlass).navigationBarsPadding()) {
        HorizontalDivider(thickness = 0.5.dp, color = Brand.Separator)
        Row(Modifier.fillMaxWidth().height(TabBarHeight), horizontalArrangement = Arrangement.SpaceEvenly) {
            Tab.entries.forEach { t ->
                val color = if (t == current) Brand.Accent else Brand.Secondary
                Column(
                    Modifier.weight(1f).height(TabBarHeight)
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onTab(t) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Icon(t.icon, null, tint = color, modifier = Modifier.size(26.dp))
                    Text(t.label, style = Type.Caption2.copy(letterSpacing = Type.Caption.letterSpacing), color = color)
                }
            }
        }
    }
}
