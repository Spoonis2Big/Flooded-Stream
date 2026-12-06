package app.floodedstream.ui

import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.tv.material3.ExperimentalTvMaterial3Api

/** The palette of the Windows app (App.xaml), so all Flooded Stream apps look alike. */
object Brand {
    val Bg = Color(0xFF0F1115)
    val Panel = Color(0xFF171A21)
    val Raised = Color(0xFF222631)
    val Hover = Color(0xFF2A2F3C)
    val Line = Color(0xFF2E3340)
    val Text = Color(0xFFE8EAF0)
    val Muted = Color(0xFF8B91A1)
    val Accent = Color(0xFF4C8DFF)
    val Star = Color(0xFFFFC24C)
    val NowBlock = Color(0xFF1F3358)
}

private val phoneColors = darkColorScheme(
    primary = Brand.Accent,
    onPrimary = Color.White,
    secondary = Brand.Accent,
    background = Brand.Bg,
    onBackground = Brand.Text,
    surface = Brand.Panel,
    onSurface = Brand.Text,
    surfaceVariant = Brand.Raised,
    onSurfaceVariant = Brand.Muted,
    surfaceContainer = Brand.Panel,
    surfaceContainerHigh = Brand.Raised,
    outline = Brand.Line,
)

@OptIn(ExperimentalTvMaterial3Api::class)
private val tvColors = androidx.tv.material3.darkColorScheme(
    primary = Brand.Accent,
    onPrimary = Color.White,
    background = Brand.Bg,
    onBackground = Brand.Text,
    surface = Brand.Panel,
    onSurface = Brand.Text,
    surfaceVariant = Brand.Raised,
    onSurfaceVariant = Brand.Muted,
    inverseSurface = Brand.Text,
    inverseOnSurface = Brand.Bg,
)

/** Both themes are set, so shared screens (setup, player) can use Material 3 on the TV too. */
@Composable
fun FloodedTheme(content: @Composable () -> Unit) {
    androidx.compose.material3.MaterialTheme(colorScheme = phoneColors) {
        androidx.tv.material3.MaterialTheme(colorScheme = tvColors, content = content)
    }
}
