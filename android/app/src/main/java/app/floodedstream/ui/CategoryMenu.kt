package app.floodedstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import app.floodedstream.LiveActions
import app.floodedstream.core.ChannelCatalog

/** One thing that can be done with a live TV category. */
class CategoryChoice(val label: String, val action: () -> Unit)

/** What holding a category offers: hide it, or move it to another section. */
class CategoryChoices(val title: String, val hint: String, val hide: CategoryChoice, val moves: List<CategoryChoice>)

/** The choices for category [id], or null when it can't be hidden or moved (All channels, Favorites) or is gone. */
fun categoryChoices(catalog: ChannelCatalog, id: String, live: LiveActions): CategoryChoices? {
    val category = catalog.categories(emptySet(), subcategories = true).firstOrNull { it.id == id && !it.isBuiltIn } ?: return null
    fun move(label: String, section: String?) = CategoryChoice(label) { live.moveCategory(id, section) }
    return CategoryChoices(
        title = category.name,
        hint = if (category.isSection) "Move all ${catalog.subcategories(id).size} of its groups to" else "Move to",
        hide = CategoryChoice(if (category.isSection) "Hide this section" else "Hide this category") { live.hideCategory(id) },
        moves = buildList {
            if (catalog.isMoved(id)) add(move("Back to where it was", null))
            if (catalog.canStandAlone(id)) add(move("On its own, outside ${catalog.parentOf(id)?.name}", ""))
            catalog.moveTargets(id).forEach { add(move(it, it)) }
        },
    )
}

/** Phone and tablet: the menu that touching and holding a live TV category opens. */
@Composable
fun CategoryMenu(catalog: ChannelCatalog, id: String, live: LiveActions, onClose: () -> Unit) {
    val choices = categoryChoices(catalog, id, live) ?: return
    Dialog(onClose) {
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Brand.Raised).padding(vertical = 12.dp)) {
            Text(choices.title, style = Type.Headline, color = Brand.Text, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
            LazyColumn(Modifier.heightIn(max = 460.dp)) {
                item { ChoiceRow(choices.hide, onClose) }
                item { Text(choices.hint, style = Type.Footnote, color = Brand.Secondary, modifier = Modifier.padding(start = 16.dp, top = 14.dp, bottom = 4.dp)) }
                items(choices.moves) { ChoiceRow(it, onClose) }
            }
        }
    }
}

@Composable
private fun ChoiceRow(choice: CategoryChoice, onClose: () -> Unit) {
    GroupRow(onClick = { choice.action(); onClose() }) {
        Text(choice.label, style = Type.Body, color = Brand.Text, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
