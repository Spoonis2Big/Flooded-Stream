package app.floodedstream.ui

import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/**
 * A native-feeling dark palette: true black background, layered greys for cards and controls,
 * the brand blue as the only accent. Shared by the phone, tablet and TV interfaces.
 */
object Brand {
    val Bg = Color(0xFF000000)
    val Cell = Color(0xFF1C1C1E)        // grouped rows, cards
    val Raised = Color(0xFF2C2C2E)      // controls on cards, logo tiles
    val Raised2 = Color(0xFF3A3A3C)
    val Separator = Color(0xFF38383A)
    val Text = Color(0xFFFFFFFF)
    val Secondary = Color(0x99EBEBF5)   // 60 %
    val Tertiary = Color(0x4DEBEBF5)    // 30 %
    val Accent = Color(0xFF4C8DFF)
    val Star = Color(0xFFFFD60A)
    val Live = Color(0xFFFF453A)
    val BarGlass = Color(0xF7121214)    // overlays over content
    val SectionGrey = Color(0xFF8E8E93) // section titles ("Continue watching")
    val Glass = Color(0xD92C2C2E)       // pills, round buttons, floating tab bar
    val GlassStroke = Color(0x29FFFFFF)
    val TabSelected = Color(0xFF151517)
    val LogoTile = Color(0xFFB8B8BD)    // light tile behind channel logos (most are dark on transparent)
}

/** Type scale modelled on the large-title style: big bold titles, 17 sp body, tight letter spacing. */
object Type {
    val LargeTitle = TextStyle(fontSize = 34.sp, lineHeight = 41.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.01).em)
    val Title1 = TextStyle(fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.01).em)
    val Title2 = TextStyle(fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.005).em)
    val Title3 = TextStyle(fontSize = 20.sp, lineHeight = 25.sp, fontWeight = FontWeight.SemiBold)
    val Headline = TextStyle(fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.005).em)
    val Body = TextStyle(fontSize = 17.sp, lineHeight = 22.sp, letterSpacing = (-0.005).em)
    val Callout = TextStyle(fontSize = 16.sp, lineHeight = 21.sp)
    val Subhead = TextStyle(fontSize = 15.sp, lineHeight = 20.sp)
    val Footnote = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    val Caption = TextStyle(fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.Medium)
    val Caption2 = TextStyle(fontSize = 11.sp, lineHeight = 13.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.04.em)
}

private val phoneColors = darkColorScheme(
    primary = Brand.Accent,
    onPrimary = Color.White,
    secondary = Brand.Accent,
    background = Brand.Bg,
    onBackground = Brand.Text,
    surface = Brand.Bg,
    onSurface = Brand.Text,
    surfaceVariant = Brand.Cell,
    onSurfaceVariant = Brand.Secondary,
    surfaceContainerLowest = Brand.Bg,
    surfaceContainerLow = Brand.Cell,
    surfaceContainer = Brand.Cell,
    surfaceContainerHigh = Brand.Raised,
    surfaceContainerHighest = Brand.Raised2,
    outline = Brand.Separator,
    outlineVariant = Brand.Separator,
    error = Brand.Live,
)

private val phoneType = Typography(
    displaySmall = Type.LargeTitle,
    headlineLarge = Type.LargeTitle,
    headlineMedium = Type.Title1,
    headlineSmall = Type.Title2,
    titleLarge = Type.Title3,
    titleMedium = Type.Headline,
    titleSmall = Type.Subhead.copy(fontWeight = FontWeight.SemiBold),
    bodyLarge = Type.Body,
    bodyMedium = Type.Subhead,
    bodySmall = Type.Footnote,
    labelLarge = Type.Callout.copy(fontWeight = FontWeight.SemiBold),
    labelMedium = Type.Caption,
    labelSmall = Type.Caption2,
)

private val tvColors = androidx.tv.material3.darkColorScheme(
    primary = Brand.Accent,
    onPrimary = Color.White,
    background = Brand.Bg,
    onBackground = Brand.Text,
    surface = Brand.Cell,
    onSurface = Brand.Text,
    surfaceVariant = Brand.Raised,
    onSurfaceVariant = Brand.Secondary,
    inverseSurface = Color.White,
    inverseOnSurface = Color.Black,
)

/** Both themes are set, so shared pieces (settings, player) can use Material 3 on the TV too. */
@Composable
fun FloodedTheme(content: @Composable () -> Unit) {
    androidx.compose.material3.MaterialTheme(colorScheme = phoneColors, typography = phoneType) {
        androidx.tv.material3.MaterialTheme(colorScheme = tvColors, content = content)
    }
}
