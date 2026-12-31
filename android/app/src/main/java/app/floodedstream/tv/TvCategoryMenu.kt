package app.floodedstream.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.tv.material3.Text
import app.floodedstream.LiveActions
import app.floodedstream.core.ChannelCatalog
import app.floodedstream.ui.Brand
import app.floodedstream.ui.CategoryChoice
import app.floodedstream.ui.Type
import app.floodedstream.ui.categoryChoices

/** TV: the menu that holding OK on a live TV category opens: hide it, or move it to another section. */
@Composable
fun TvCategoryMenu(catalog: ChannelCatalog, id: String, live: LiveActions, onClose: () -> Unit) {
    val choices = categoryChoices(catalog, id, live) ?: return
    val first = remember { FocusRequester() }
    // OK is still held down when the menu opens: nothing counts until a key is pressed anew.
    var ready by remember { mutableStateOf(false) }
    Dialog(onClose) {
        LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
        Column(
            Modifier.width(460.dp).tvPanel().padding(16.dp).onPreviewKeyEvent {
                if (!ready && it.type == KeyEventType.KeyDown && it.nativeKeyEvent.repeatCount == 0) ready = true
                !ready
            },
        ) {
            Text(choices.title, style = Type.Title3, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 12.dp, bottom = 8.dp))
            LazyColumn(Modifier.heightIn(max = 400.dp), contentPadding = PaddingValues(4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                item { Choice(choices.hide, onClose, Modifier.focusRequester(first)) }
                item { Text(choices.hint, style = Type.Footnote, color = Brand.Secondary, modifier = Modifier.padding(start = 16.dp, top = 10.dp, bottom = 4.dp)) }
                items(choices.moves) { Choice(it, onClose) }
            }
        }
    }
}

@Composable
private fun Choice(choice: CategoryChoice, onClose: () -> Unit, modifier: Modifier = Modifier) {
    FocusPill({ choice.action(); onClose() }, modifier.fillMaxWidth(), focusedScale = 1.02f) {
        Text(choice.label, style = Type.Callout, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp))
    }
}
