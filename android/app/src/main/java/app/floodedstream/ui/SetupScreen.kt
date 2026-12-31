package app.floodedstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.style.TextOverflow
import app.floodedstream.BuildConfig
import app.floodedstream.LiveActions
import app.floodedstream.LiveState
import app.floodedstream.VodActions
import app.floodedstream.VodState
import app.floodedstream.core.VodKind
import app.floodedstream.phone.title
import app.floodedstream.data.SourceSettings
import app.floodedstream.data.SourceSettings.Mode

/**
 * Settings as a grouped form: provider type as a segmented control, then labelled fields.
 * Shared by phone, tablet and TV (on TV, OK on a field opens the on-screen keyboard).
 */
@Composable
fun SetupScreen(
    initial: SourceSettings,
    onSave: (SourceSettings) -> Unit,
    onCancel: (() -> Unit)?,
    modifier: Modifier = Modifier,
    showTitle: Boolean = true,
    /** Categories hidden from Live TV, Movies and Series; null on first run, when there are none to show. */
    hidden: List<HiddenCategory>? = null,
) {
    var mode by rememberSaveable { mutableStateOf(initial.mode) }
    var server by rememberSaveable { mutableStateOf(initial.server) }
    var username by rememberSaveable { mutableStateOf(initial.username) }
    var password by rememberSaveable { mutableStateOf(initial.password) }
    var playlistUrl by rememberSaveable { mutableStateOf(initial.playlistUrl) }
    var guideUrl by rememberSaveable { mutableStateOf(initial.guideUrl) }
    var tmdbKey by rememberSaveable { mutableStateOf(initial.tmdbKey) }
    var iptvOrgLogos by rememberSaveable { mutableStateOf(initial.iptvOrgLogos) }
    val result = SourceSettings(mode, server, username, password, playlistUrl, guideUrl, tmdbKey, iptvOrgLogos)

    Column(modifier.verticalScroll(rememberScrollState()).padding(bottom = 32.dp)) {
        if (showTitle) {
            Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, top = 12.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Settings", style = Type.LargeTitle, color = Brand.Text, modifier = Modifier.weight(1f))
                if (onCancel != null) TextButtonLike("Cancel", onClick = onCancel)
            }
        }

        GroupHeader("Provider")
        Segmented(
            options = listOf("Xtream Codes", "M3U Playlist"),
            selected = if (mode == Mode.Xtream) 0 else 1,
            onSelect = { mode = if (it == 0) Mode.Xtream else Mode.Playlist },
            modifier = Modifier.padding(horizontal = 16.dp),
        )
        Spacer(Modifier.height(16.dp))

        InsetGroup {
            when (mode) {
                Mode.Xtream -> {
                    FieldRow("Server", server, { server = it }, "http://host:port", KeyboardType.Uri)
                    GroupDivider()
                    FieldRow("Username", username, { username = it }, "Required")
                    GroupDivider()
                    FieldRow("Password", password, { password = it }, "Required", KeyboardType.Password, secret = true)
                }
                Mode.Playlist -> FieldRow("Playlist", playlistUrl, { playlistUrl = it }, "https://…/playlist.m3u", KeyboardType.Uri)
            }
        }
        GroupFooter(
            if (mode == Mode.Xtream) "The login your provider gave you. Live TV, the TV guide, movies and series all come from it."
            else "A playlist URL. A get.php link is recognised as an Xtream login.",
        )

        GroupHeader("TV Guide")
        InsetGroup {
            FieldRow("XMLTV URL", guideUrl, { guideUrl = it }, if (mode == Mode.Xtream) "From the login" else "Optional", KeyboardType.Uri)
        }
        GroupFooter("Plain or .gz. Leave empty to use the provider's guide.")

        GroupHeader("Movie & Series Details")
        InsetGroup {
            FieldRow("TMDB key", tmdbKey, { tmdbKey = it }, "Optional")
        }
        GroupFooter(
            "Fills in posters, plots, cast and ratings your provider leaves out. Get a free key at themoviedb.org: " +
                "sign up, then Settings › API. Either the API key or the read access token works. " +
                "This product uses the TMDB API but is not endorsed or certified by TMDB.",
        )

        GroupHeader("Channel Logos")
        InsetGroup {
            GroupRow(onClick = { iptvOrgLogos = !iptvOrgLogos }) {
                Text("Fill missing logos", style = Type.Body, color = Brand.Text, modifier = Modifier.weight(1f))
                Switch(checked = iptvOrgLogos, onCheckedChange = null)
            }
        }
        GroupFooter(
            "Gives channels with no logo one from the public iptv-org channel database, matched by guide id, " +
                "call sign or name in the channel's own country. Downloads about 14 MB once a week.",
        )

        if (hidden != null) {
            GroupHeader("Hidden Categories")
            InsetGroup {
                if (hidden.isEmpty()) GroupRow { Text("None", style = Type.Body, color = Brand.Secondary) }
                hidden.forEachIndexed { i, h ->
                    if (i > 0) GroupDivider()
                    GroupRow(onClick = h.show) {
                        Text(h.label, style = Type.Body, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        Text("Show", style = Type.Body, color = Brand.Accent)
                    }
                }
            }
            GroupFooter("Touch and hold (on TV: hold OK on) a category in Live TV, or a row's title in Movies and Series, to hide it. Live TV categories can also be moved to another section there. Channels in a hidden category stay in Favorites.")
        }

        Spacer(Modifier.height(24.dp))
        Box(
            Modifier.padding(horizontal = 16.dp).fillMaxWidth().height(50.dp).clip(RoundedCornerShape(12.dp))
                .background(if (result.isConfigured) Brand.Accent else Brand.Raised)
                .clickable(enabled = result.isConfigured) { onSave(result) },
            contentAlignment = Alignment.Center,
        ) {
            Text("Load Channels", style = Type.Headline, color = if (result.isConfigured) Color.White else Brand.Tertiary)
        }

        Spacer(Modifier.height(28.dp))
        Text(
            "Flooded Stream ${BuildConfig.VERSION_NAME}\nA player: it comes with no channels.",
            style = Type.Footnote, color = Brand.Tertiary, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun GroupHeader(text: String) {
    Text(
        text.uppercase(), style = Type.Footnote, color = Brand.Secondary,
        modifier = Modifier.padding(start = 32.dp, top = 22.dp, bottom = 7.dp),
    )
}

@Composable
private fun GroupFooter(text: String) {
    Text(text, style = Type.Footnote, color = Brand.Secondary, modifier = Modifier.padding(start = 32.dp, end = 32.dp, top = 7.dp))
}

@Composable
private fun FieldRow(
    label: String,
    value: String,
    onChange: (String) -> Unit,
    placeholder: String,
    keyboard: KeyboardType = KeyboardType.Text,
    secret: Boolean = false,
) {
    GroupRow {
        Text(label, style = Type.Body, color = Brand.Text, modifier = Modifier.width(104.dp))
        Box(Modifier.weight(1f)) {
            if (value.isEmpty()) Text(placeholder, style = Type.Body, color = Brand.Tertiary, maxLines = 1)
            BasicTextField(
                value = value,
                onValueChange = onChange,
                singleLine = true,
                textStyle = Type.Body.copy(color = Brand.Text),
                cursorBrush = SolidColor(Brand.Accent),
                visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(keyboardType = keyboard, autoCorrectEnabled = false),
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

/** Segmented control: a grey track with a raised thumb on the chosen option. */
@Composable
fun Segmented(options: List<String>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier.fillMaxWidth().height(34.dp).clip(RoundedCornerShape(9.dp)).background(Brand.Cell).padding(2.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        options.forEachIndexed { i, label ->
            Box(
                Modifier.weight(1f).height(30.dp).clip(RoundedCornerShape(7.dp))
                    .background(if (i == selected) Brand.Raised2 else Color.Transparent)
                    .clickable { onSelect(i) },
                contentAlignment = Alignment.Center,
            ) {
                Text(label, style = Type.Footnote.copy(fontWeight = if (i == selected) FontWeight.SemiBold else FontWeight.Medium), color = Brand.Text)
            }
        }
    }
}

@Composable
fun TextButtonLike(text: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Text(
        text, style = Type.Body, color = Brand.Accent,
        modifier = modifier.clip(RoundedCornerShape(8.dp)).clickable(onClick = onClick).padding(horizontal = 8.dp, vertical = 6.dp),
    )
}

/** A hidden category as Settings lists it, with what showing it again does. */
data class HiddenCategory(val key: String, val label: String, val show: () -> Unit)

/** Every hidden Live TV, movie and series category the current lists have. */
fun hiddenCategories(state: LiveState, vod: VodState, live: LiveActions, vodActions: VodActions): List<HiddenCategory> =
    state.catalog.hiddenCategories.map { c -> HiddenCategory("live:" + c.id, c.name) { live.showCategory(c.id) } } +
        VodKind.entries.flatMap { kind ->
            vod.section(kind).provided?.hiddenCategories(vod.hiddenIds(kind)).orEmpty().map { c ->
                HiddenCategory("${kind.name}:${c.id}", "${c.name}  ·  ${kind.title}") { vodActions.showVodCategory(kind, c.id) }
            }
        }
