package app.floodedstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The translucent capsule look used for pills, round buttons and the tab bar. */
fun Modifier.glass(shape: androidx.compose.ui.graphics.Shape = CircleShape): Modifier =
    this.clip(shape).background(Brand.Glass).border(0.75.dp, Brand.GlassStroke, shape)

@Composable
fun GlassCircle(icon: ImageVector, description: String?, onClick: () -> Unit, modifier: Modifier = Modifier, size: Dp = 46.dp, tint: Color = Color.White) {
    Box(modifier.size(size).glass().clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, description, tint = tint, modifier = Modifier.size(size * 0.5f))
    }
}

/** Big title in a capsule, optionally with a dropdown chevron: the top-left of every main screen. */
@Composable
fun TitlePill(title: String, modifier: Modifier = Modifier, chevron: Boolean = false, leading: (@Composable () -> Unit)? = null, onClick: (() -> Unit)? = null) {
    Row(
        modifier.height(46.dp).glass().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(start = if (leading != null) 8.dp else 18.dp, end = if (chevron) 12.dp else 18.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leading != null) {
            leading()
            Spacer(Modifier.width(10.dp))
        }
        Text(title, style = Type.Title1.copy(fontSize = 26.sp, fontWeight = FontWeight.SemiBold), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 240.dp))
        if (chevron) Icon(Icons.Rounded.KeyboardArrowDown, null, tint = Color.White, modifier = Modifier.padding(start = 2.dp).size(26.dp))
    }
}

/** Several icon buttons sharing one capsule (settings + search on Home). */
@Composable
fun GlassButtonGroup(buttons: List<Triple<ImageVector, String, () -> Unit>>, modifier: Modifier = Modifier) {
    Row(modifier.height(46.dp).glass().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        buttons.forEach { (icon, description, onClick) ->
            Box(Modifier.size(46.dp, 46.dp).clip(CircleShape).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
                Icon(icon, description, tint = Color.White, modifier = Modifier.size(24.dp))
            }
        }
    }
}

/** Top row of a main screen: title pill on the left, buttons on the right, below the status bar. */
@Composable
fun HeaderBar(
    modifier: Modifier = Modifier,
    horizontalPadding: Dp = 18.dp,
    start: @Composable RowScope.() -> Unit,
    end: @Composable RowScope.() -> Unit = {},
) {
    Row(
        modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = horizontalPadding, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        start()
        Spacer(Modifier.weight(1f))
        end()
    }
}

/** The capsule search bar. Read-only when [onClick] is given (it opens the search screen). */
@Composable
fun SearchCapsule(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "Search",
    onClick: (() -> Unit)? = null,
    focusRequester: FocusRequester? = null,
) {
    Row(
        modifier.fillMaxWidth().height(40.dp).clip(CircleShape).background(Color(0xFF1C1C1E)).border(0.75.dp, Brand.GlassStroke, CircleShape)
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Rounded.Search, null, tint = Color.White, modifier = Modifier.size(22.dp))
        Box(Modifier.weight(1f).padding(horizontal = 10.dp)) {
            if (value.isEmpty()) Text(placeholder, color = Brand.SectionGrey, style = Type.Body, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (onClick == null) {
                BasicTextField(
                    value = value,
                    onValueChange = onValueChange,
                    singleLine = true,
                    textStyle = Type.Body.copy(color = Brand.Text),
                    cursorBrush = SolidColor(Brand.Accent),
                    modifier = Modifier.fillMaxWidth().then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier),
                )
            }
        }
        if (value.isNotEmpty() && onClick == null) {
            Icon(Icons.Rounded.Cancel, "Clear", tint = Brand.Secondary, modifier = Modifier.size(20.dp).clip(CircleShape).clickable { onValueChange("") })
        }
    }
}

/** Grey section title with an optional "view all" on the right. [onLongClick]: touch and hold the title. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SectionHeader(title: String, modifier: Modifier = Modifier, onViewAll: (() -> Unit)? = null, onLongClick: (() -> Unit)? = null) {
    val hold = if (onLongClick != null) Modifier.combinedClickable(onClick = {}, onLongClick = onLongClick) else Modifier
    Row(modifier.fillMaxWidth().then(hold).padding(start = 18.dp, end = 18.dp, top = 26.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = Type.Title2.copy(fontWeight = FontWeight.SemiBold), color = Brand.SectionGrey, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        if (onViewAll != null) {
            Text("view all", style = Type.Body.copy(fontSize = 18.sp), color = Color.White,
                modifier = Modifier.clip(CircleShape).clickable(onClick = onViewAll).padding(horizontal = 6.dp, vertical = 2.dp))
        }
    }
}

data class TabItem(val label: String, val icon: ImageVector)

val TabBarSpace = 96.dp

/** Floating capsule tab bar; the current tab sits on a darker pill in the accent colour. */
@Composable
fun FloatingTabBar(items: List<TabItem>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 18.dp, vertical = 10.dp), contentAlignment = Alignment.Center) {
        Row(
            Modifier.widthIn(max = 520.dp).fillMaxWidth().height(66.dp).glass().padding(5.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            items.forEachIndexed { i, item ->
                val isSelected = i == selected
                val color = if (isSelected) Brand.Accent else Color.White
                Column(
                    Modifier.weight(1f).height(56.dp).clip(CircleShape)
                        .background(if (isSelected) Brand.TabSelected else Color.Transparent)
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onSelect(i) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Icon(item.icon, null, tint = color, modifier = Modifier.size(25.dp))
                    Text(item.label, style = Type.Caption.copy(fontSize = 11.sp), color = color, maxLines = 1)
                }
            }
        }
    }
}
