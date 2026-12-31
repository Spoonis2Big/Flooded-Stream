package app.floodedstream.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Text
import app.floodedstream.AppViewModel
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.R
import app.floodedstream.VodActions
import app.floodedstream.VodState
import app.floodedstream.core.VodKind
import app.floodedstream.data.SourceSettings
import app.floodedstream.ui.Brand
import app.floodedstream.ui.SetupScreen
import app.floodedstream.ui.hiddenCategories
import app.floodedstream.ui.Type
import app.floodedstream.ui.rememberNow
import java.time.Instant

/** The TV interface's sections, in a glass capsule along the top (as on Roku). */
enum class TvSection(val label: String) { Home("Home"), Live("Live TV"), Guide("TV Guide"), Movies("Movies"), Series("Series"), Search("Search"), Settings("Settings") }

/**
 * Android TV, Google TV and Fire TV. The same look as the phone app, laid out for a remote: sections in a capsule
 * at the top (◀ ▶ switch, ▼ enters), cards that zoom inside a white ring, rows and buttons that turn white.
 */
@Composable
fun TvApp(vm: AppViewModel) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val vod by vm.vod.collectAsStateWithLifecycle()
    val now by rememberNow()
    TvShell(state, vod, settings, now, vm, vm)
}

@Composable
fun TvShell(
    state: LiveState,
    vod: VodState,
    settings: SourceSettings?,
    now: Instant,
    live: LiveActions,
    vodActions: VodActions,
    initialSection: TvSection = TvSection.Home,
    focusContent: Boolean = false,
) {
    var section by rememberSaveable { mutableStateOf(initialSection) }
    var search by rememberSaveable { mutableStateOf("") }
    var tabsHaveFocus by remember { mutableStateOf(false) }
    val tabFocus = remember { FocusRequester() }
    val sections = TvSection.entries.filter { vod.available || (it != TvSection.Movies && it != TvSection.Series) }

    // "Settings" asked for elsewhere (e.g. after a load error) opens the Settings section.
    LaunchedEffect(state.showSetup) {
        if (state.showSetup && settings?.isConfigured == true) {
            section = TvSection.Settings
            live.openSetup(false)
        }
    }

    Box(Modifier.fillMaxSize().background(Brand.Bg)) {
        when {
            settings == null -> CircularProgressIndicator(Modifier.align(Alignment.Center), color = Brand.Secondary)
            !settings.isConfigured -> Box(Modifier.align(Alignment.Center).padding(vertical = 27.dp).widthIn(max = 680.dp).tvPanel().padding(vertical = 12.dp)) {
                SetupScreen(settings, live::saveSettings, onCancel = null)
            }
            state.multiview != null -> TvMultiview(state, now, live)
            state.playing != null -> TvPlayer(state, now, live)
            vod.playback != null -> TvVodPlayer(vod.playback, vodActions)
            vod.details != null -> TvDetails(vod.details, vod, vodActions)
            else -> {
                // Start (and come back from the player or a details page) on the tabs.
                LaunchedEffect(Unit) { if (!focusContent) runCatching { tabFocus.requestFocus() } }
                // Back: from the content to the tabs, from the tabs to Home, from Home's tabs out of the app.
                BackHandler(enabled = !tabsHaveFocus || section != TvSection.Home) {
                    if (!tabsHaveFocus) runCatching { tabFocus.requestFocus() } else section = TvSection.Home
                }
                Box(Modifier.fillMaxSize()) {
                    when (section) {
                        TvSection.Home -> TvHome(state, vod, now, live, vodActions, focusContent)
                        TvSection.Live -> TvLive(state, now, live, focusContent)
                        TvSection.Guide -> TvGuide(state, now, live, focusContent)
                        TvSection.Movies -> TvBrowse(VodKind.Movie, vod, vodActions, focusContent)
                        TvSection.Series -> TvBrowse(VodKind.Series, vod, vodActions, focusContent)
                        TvSection.Search -> TvSearch(search, { search = it }, state, vod, now, live, vodActions)
                        TvSection.Settings -> Box(Modifier.fillMaxSize().padding(top = 96.dp, bottom = 27.dp), contentAlignment = Alignment.TopCenter) {
                            Box(Modifier.widthIn(max = 680.dp).tvPanel().padding(vertical = 12.dp)) {
                                SetupScreen(settings, live::saveSettings, onCancel = null, showTitle = false,
                                    hidden = hiddenCategories(state, vod, live, vodActions))
                            }
                        }
                    }
                    TopBar(sections, section, { section = it }, Modifier.onFocusChanged { tabsHaveFocus = it.hasFocus }, tabFocus)
                }
            }
        }
    }
}

@Composable
private fun TopBar(sections: List<TvSection>, selected: TvSection, onSelect: (TvSection) -> Unit, modifier: Modifier, focus: FocusRequester) {
    Row(
        Modifier.fillMaxWidth().padding(start = TvSide, end = TvSide, top = TvTop),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Image(painterResource(R.mipmap.ic_launcher), null, Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)))
        Spacer(Modifier.width(10.dp))
        Text("Flooded Stream", style = Type.Headline.copy(fontWeight = FontWeight.Bold), color = Brand.Text)
        Spacer(Modifier.weight(1f))
        Row(
            modifier.clip(CircleShape).background(Brand.Glass).border(1.dp, Brand.GlassStroke, CircleShape).padding(4.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            sections.forEach { s ->
                FocusPill(
                    onClick = { onSelect(s) },
                    selected = s == selected,
                    onFocus = { onSelect(s) }, // as on Roku, moving along the tabs switches section
                    modifier = if (s == selected) Modifier.focusRequester(focus) else Modifier,
                    focusedScale = 1f,
                ) {
                    Text(s.label, style = Type.Subhead.copy(fontWeight = FontWeight.SemiBold), modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp))
                }
            }
        }
        Spacer(Modifier.weight(1f))
        Spacer(Modifier.width(150.dp)) // balances the logo so the capsule sits in the middle
    }
}

/** Centred message with an optional action, for errors and empty sections. */
@Composable
fun TvMessage(title: String, message: String?, action: Pair<String, () -> Unit>? = null) {
    Box(Modifier.fillMaxSize().padding(top = 96.dp), contentAlignment = Alignment.Center) {
        Column(Modifier.widthIn(max = 560.dp).tvPanel().padding(28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(title, style = Type.Title2, color = Brand.Text)
            if (message != null) Text(message, style = Type.Body, color = Brand.Secondary, modifier = Modifier.padding(top = 8.dp))
            if (action != null) TvButton(action.first, null, action.second, Modifier.padding(top = 20.dp))
        }
    }
}
