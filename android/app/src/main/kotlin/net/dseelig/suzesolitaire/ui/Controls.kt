package net.dseelig.suzesolitaire.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.pm.PackageManager
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Snackbar
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.activity.compose.LocalActivity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import net.dseelig.suzesolitaire.DebugAccess
import net.dseelig.suzesolitaire.GameViewModel
import net.dseelig.suzesolitaire.R
import net.dseelig.suzesolitaire.game.Dealing
import net.dseelig.suzesolitaire.game.Pile
import net.dseelig.suzesolitaire.game.PlayState
import net.dseelig.suzesolitaire.game.Spot
import net.dseelig.suzesolitaire.game.Variant
import net.dseelig.suzesolitaire.store.UpgradeState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

// New Game in the top left corner, Undo in the top right, the menu in the bottom right with the score beside it, and the
// "nothing to play" banner above them.  These are Material 3 filled tonal icon buttons, Android's counterpart to the iOS
// app's glass buttons.
@Composable
fun Controls(vm: GameViewModel, layout: TableLayout, onHowToPlay: () -> Unit, onStats: () -> Unit, onChooseCardBack: () -> Unit) {
    val iconSize = if (layout.roomy) 28.dp else 24.dp
    CornerButton(layout.newGame, "New Game", R.drawable.ic_new_game, iconSize, order = 0f, onClick = vm::newGame)
    CornerButton(layout.undo, "Undo", R.drawable.ic_undo, iconSize, order = 1f, enabled = vm.canUndo, onClick = vm::undo)
    var showUnlock by remember { mutableStateOf(false) }
    Score(vm, layout, onTap = onStats, onLongPress = { showUnlock = true })
    if (showUnlock) {
        DebugUnlock(vm) { showUnlock = false }
    }
    Box(Modifier
        .offset(layout.menu.left.dp, layout.menu.top.dp)
        .zIndex(20_000f)
        .semantics { traversalIndex = 4f }) {
        var open by remember { mutableStateOf(false) }
        CornerButton(Box(0f, 0f, layout.buttonSize, layout.buttonSize), "More", R.drawable.ic_more, iconSize, order = 4f) { open = true }
        Menu(vm, open, onDismiss = { open = false }, onHowToPlay, onStats, onChooseCardBack)
    }
    NoMovesBanner(vm, layout)
    Dialogs(vm)
    Announcer(vm)
}

@Composable
private fun CornerButton(box: Box, label: String, icon: Int, iconSize: androidx.compose.ui.unit.Dp, order: Float, enabled: Boolean = true, onClick: () -> Unit) {
    FilledTonalIconButton(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier
            .offset(box.left.dp, box.top.dp)
            .size(box.width.dp)
            .zIndex(20_000f)
            .semantics { traversalIndex = order },
    ) {
        Icon(painterResource(icon), contentDescription = label, modifier = Modifier.size(iconSize))
    }
}

// The score, wins and losses on the felt beside the menu button: following the font size set in Settings, up to twice as
// big, and shrinking to fit when they'd run into the button.  A tap on it shows the Stats page, and a long press unlocks
// the Debug menu (see DebugAccess).
@Composable
private fun Score(vm: GameViewModel, layout: TableLayout, onTap: () -> Unit, onLongPress: () -> Unit) {
    val colors = LocalTableColors.current
    val game = vm.game
    val scale = LocalDensity.current.fontScale
    val base = if (layout.roomy) 24f else 17f
    val size = base * minOf(scale, 2f) / scale
    val money = if (game.score < 0) "$-${-game.score}" else "$${game.score}"
    // Only Suze plays for money
    val text = buildAnnotatedString {
        if (vm.variant == Variant.Suze) {
            withStyle(SpanStyle(color = if (game.score < 0) colors.negativeScore else colors.score)) { append(money) }
            append("   ")
        }
        withStyle(SpanStyle(color = colors.score)) { append("Wins: ${game.wins}   Losses: ${game.losses}") }
    }
    Box(Modifier
        .offset(layout.score.left.dp, layout.score.top.dp)
        .size(layout.score.width.dp, layout.score.height.dp)
        .pointerInput(Unit) { detectTapGestures(onTap = { onTap() }, onLongPress = { onLongPress() }) }
        .semantics { traversalIndex = 3f }
        .clearAndSetSemantics {
            contentDescription = "$money, Wins: ${game.wins}, Losses: ${game.losses}"
            role = Role.Button
            onClick(label = "Show stats") { onTap(); true }
        },
        contentAlignment = Alignment.CenterStart) {
        BasicText(text, maxLines = 1, style = TextStyle(fontFamily = ScoreFont),
            autoSize = TextAutoSize.StepBased(minFontSize = (size * 0.5f).sp, maxFontSize = size.sp, stepSize = 0.5.sp))
        vm.scoreFloat?.let { (amount, serial) -> key(serial) { ScoreFloat(amount, size) } }
    }
}

const val SCORE_FLOAT_MS = 1400

// An amount floating up off the score, in red, fading as it goes, as on iOS
@Composable
private fun ScoreFloat(amount: String, size: Float) {
    val colors = LocalTableColors.current
    val progress = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        progress.animateTo(1f, tween(SCORE_FLOAT_MS, easing = FastOutSlowInEasing))
    }
    if (progress.value < 1f) {
        BasicText(amount, maxLines = 1, style = TextStyle(fontFamily = ScoreFont, fontSize = size.sp, color = colors.negativeScore),
            modifier = Modifier.graphicsLayer {
                translationY = -size.sp.toPx() * 2.6f * progress.value
                // Readable for a moment, then gone
                alpha = ((1f - progress.value) / 0.5f).coerceIn(0f, 1f)
            })
    }
}

@Composable
private fun Menu(vm: GameViewModel, open: Boolean, onDismiss: () -> Unit, onHowToPlay: () -> Unit, onStats: () -> Unit, onChooseCardBack: () -> Unit) {
    val activity = LocalActivity.current
    val upgrade by vm.store.state.collectAsStateWithLifecycle()
    var showAbout by remember { mutableStateOf(false) }
    // Which page of the menu is showing; it opens on the first
    var page by remember(open) { mutableStateOf(MenuPage.Main) }
    DropdownMenu(expanded = open, onDismissRequest = onDismiss) {
        when (page) {
            MenuPage.Game -> GamePage(vm, onBack = { page = MenuPage.Main })
            MenuPage.Dealing -> DealingPage(vm, onBack = { page = MenuPage.Main })
            MenuPage.Cards -> CardsPage(vm, onBack = { page = MenuPage.Main }, onPage = { page = it })
            MenuPage.Artwork -> ArtworkPage(vm, onBack = { page = MenuPage.Cards })
            MenuPage.Back -> BackPage(vm, onDismiss, onChooseCardBack, onBack = { page = MenuPage.Cards })
            MenuPage.Main -> MainPage(vm, onDismiss, onHowToPlay, onStats, onPage = { page = it },
                onAbout = { showAbout = true }, buy = { activity?.let(vm::buyUnlimitedUndo) }, upgrade = upgrade)
        }
    }
    if (showAbout) {
        val context = LocalContext.current
        val info = remember { context.packageManager.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0)) }
        AlertDialog(
            onDismissRequest = { showAbout = false },
            title = { Text("Suze Solitaire") },
            text = { Text("Version ${info.versionName} (${info.longVersionCode})\n\nBy Kevin DeRonne and David Seelig") },
            confirmButton = { TextButton({ showAbout = false }) { Text("OK") } },
        )
    }
}

private enum class MenuPage { Main, Game, Dealing, Cards, Artwork, Back }

@Composable
private fun MainPage(vm: GameViewModel, onDismiss: () -> Unit, onHowToPlay: () -> Unit, onStats: () -> Unit, onPage: (MenuPage) -> Unit,
                     onAbout: () -> Unit, buy: () -> Unit, upgrade: UpgradeState) {
    MenuItem("Hint", onDismiss, vm::showHint)
    MenuItem("How to Play", onDismiss, onHowToPlay)
    MenuItem("Stats", onDismiss, onStats)
    HorizontalDivider()
    ToggleItem("Auto Moves", vm.autoMoves, vm::toggleAutoMoves)
    ToggleItem("Show When Stuck", vm.showsNoMoves, vm::toggleShowsNoMoves)
    ToggleItem("Highlight Drop Spot", vm.highlightsDrops, vm::toggleHighlightsDrops)
    HorizontalDivider()
    PageItem("Game", vm.variant.title) { onPage(MenuPage.Game) }
    if (Dealing.offered(vm.variant)) {
        PageItem("Dealing", vm.dealing.title) { onPage(MenuPage.Dealing) }
    }
    PageItem("Cards") { onPage(MenuPage.Cards) }
    HorizontalDivider()
    when {
        upgrade.owned -> DropdownMenuItem(
            text = { Column { Text("Unlimited Undo"); Text("Purchased. Thank you!", style = MaterialTheme.typography.bodySmall) } },
            onClick = {}, enabled = false)
        upgrade.pending -> DropdownMenuItem(
            text = { Column { Text("Unlimited Undo"); Text("Waiting for payment", style = MaterialTheme.typography.bodySmall) } },
            onClick = {}, enabled = false)
        else -> DropdownMenuItem(
            text = {
                Column {
                    Text("Unlimited Undo" + (upgrade.price?.let { " · $it" } ?: ""))
                    Text("Undo every move, even auto moves", style = MaterialTheme.typography.bodySmall)
                }
            },
            onClick = {
                onDismiss()
                buy()
            })
    }
    MenuItem("About", onDismiss, onAbout)
    if (vm.debugUnlocked) {
        DebugItems(vm, onDismiss)
    }
}

// Which game to play, each picking up where it was left, for Spider how many suits to deal, and for Klondike how many
// cards to deal at a time, as the iOS app's Game submenu.  The menu stays open, so the table behind it shows the pick.
@Composable
private fun GamePage(vm: GameViewModel, onBack: () -> Unit) {
    BackItem("Game", onBack)
    for (variant in Variant.entries) {
        RadioItem(variant.title, vm.variant == variant, variant.detail) { vm.pickVariant(variant) }
    }
    if (vm.variant == Variant.Spider) {
        HorizontalDivider()
        for (suits in listOf(1, 2, 4)) {
            RadioItem(if (suits == 1) "1 Suit" else "$suits Suits", vm.spiderSuits == suits) { vm.pickSpiderSuits(suits) }
        }
        DropdownMenuItem(text = { Text("Suits change from the next new game", style = MaterialTheme.typography.bodySmall) }, onClick = {}, enabled = false)
    }
    if (vm.variant == Variant.Klondike) {
        HorizontalDivider()
        RadioItem("Draw One", vm.klondikeDraw == 1) { vm.pickKlondikeDraw(1) }
        RadioItem("Draw Three", vm.klondikeDraw == 3) { vm.pickKlondikeDraw(3) }
        DropdownMenuItem(text = { Text("The draw changes from the next new game", style = MaterialTheme.typography.bodySmall) }, onClick = {}, enabled = false)
    }
}

// How New Game deals, from the next new game on, as the iOS app's Dealing submenu
@Composable
private fun DealingPage(vm: GameViewModel, onBack: () -> Unit) {
    BackItem("Dealing", onBack)
    for (dealing in Dealing.entries) {
        RadioItem(dealing.title, vm.dealing == dealing, dealing.detail) { vm.pickDealing(dealing) }
    }
    HorizontalDivider()
    DropdownMenuItem(text = { Text("From the next new game", style = MaterialTheme.typography.bodySmall) }, onClick = {}, enabled = false)
}

// The cards' artwork and back, each a page of its own, as the iOS app's Cards submenu
@Composable
private fun CardsPage(vm: GameViewModel, onBack: () -> Unit, onPage: (MenuPage) -> Unit) {
    BackItem("Cards", onBack)
    PageItem("Artwork", vm.pickedCardFaces?.title ?: "Default") { onPage(MenuPage.Artwork) }
    PageItem("Back", if (vm.hasCustomBack) "Photo" else "Default") { onPage(MenuPage.Back) }
}

// Which set of card faces to show, or Default for the game's own (big ranks in Abril Fatface), each with its king
// of hearts to show what it looks like.  The menu stays open, so the table behind it shows the pick.
@Composable
private fun ArtworkPage(vm: GameViewModel, onBack: () -> Unit) {
    BackItem("Artwork", onBack)
    val picked = vm.pickedCardFaces
    RadioItem("Default", picked == null, CardFaces.standard.title) { vm.pickCardFaces(null) }
    HorizontalDivider()
    for (faces in CardFaces.entries) {
        RadioItem(faces.title, picked == faces, preview = { ArtworkPreview(faces) }) { vm.pickCardFaces(faces) }
    }
}

@Composable
private fun BackPage(vm: GameViewModel, onDismiss: () -> Unit, onChooseCardBack: () -> Unit, onBack: () -> Unit) {
    BackItem("Back", onBack)
    MenuItem("Choose Photo…", onDismiss, onChooseCardBack)
    DropdownMenuItem(text = { Text("Use Default") }, enabled = vm.hasCustomBack, onClick = { onDismiss(); vm.setCardBack(null) })
}

@Composable
private fun ArtworkPreview(faces: CardFaces) {
    val resources = LocalContext.current.resources
    val width = 20.dp
    val widthPx = with(LocalDensity.current) { width.roundToPx() }
    val image by produceState<ImageBitmap?>(null, faces, widthPx) {
        value = withContext(Dispatchers.Default) { CardArt.preview(resources, faces, widthPx) }
    }
    Box(Modifier.size(width, width * TableLayout.ASPECT).clip(RoundedCornerShape(width * faces.cornerFraction))) {
        image?.let { Image(it, contentDescription = null) }
    }
}

// A row that opens another page of the menu
@Composable
private fun PageItem(text: String, detail: String? = null, onClick: () -> Unit) {
    DropdownMenuItem(
        text = { Column { Text(text); detail?.let { Text(it, style = MaterialTheme.typography.bodySmall) } } },
        trailingIcon = { Text("›", style = MaterialTheme.typography.titleLarge) },
        onClick = onClick,
    )
}

// The top of a page, going back to the one before
@Composable
private fun BackItem(text: String, onBack: () -> Unit) {
    DropdownMenuItem(
        text = { Text(text, style = MaterialTheme.typography.titleSmall) },
        leadingIcon = { Icon(painterResource(R.drawable.ic_back), contentDescription = "Back", modifier = Modifier.size(20.dp)) },
        onClick = onBack,
    )
    HorizontalDivider()
}

// The Debug section: a game one card from winning, and winning on the spot
@Composable
private fun DebugItems(vm: GameViewModel, onDismiss: () -> Unit) {
    HorizontalDivider()
    SectionLabel("Debug")
    MenuItem("Almost Won", onDismiss, vm::dealAlmostWon)
    MenuItem("Win Now", onDismiss, vm::winNow)
    if (!vm.isDebuggable) {
        HorizontalDivider()
        MenuItem("Lock Debug Menu", onDismiss, vm::lockDebug)
    }
}

@Composable
private fun SectionLabel(text: String) {
    Text(text, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(start = 12.dp, top = 8.dp, bottom = 4.dp))
}

@Composable
private fun RadioItem(text: String, selected: Boolean, detail: String? = null, preview: (@Composable () -> Unit)? = null, onClick: () -> Unit) {
    DropdownMenuItem(
        text = { Column { Text(text); detail?.let { Text(it, style = MaterialTheme.typography.bodySmall) } } },
        leadingIcon = { RadioButton(selected = selected, onClick = null) },
        trailingIcon = preview,
        onClick = onClick,
        modifier = Modifier.semantics { this.selected = selected },
    )
}

// Shows this phone's code, to be signed by scripts/debug-unlock.sh, and takes the unlock it prints
@Composable
private fun DebugUnlock(vm: GameViewModel, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val code = DebugAccess.pretty(vm.deviceCode)
    if (vm.debugUnlocked) {
        AlertDialog(
            onDismissRequest = onDismiss,
            title = { Text("Debug Menu") },
            text = { Text("The Debug menu is on for this phone ($code).") },
            confirmButton = { TextButton(onDismiss) { Text("OK") } },
        )
        return
    }
    var unlock by remember { mutableStateOf("") }
    var wrong by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Debug Menu") },
        text = {
            Column {
                Text("This phone's code is $code. Paste the unlock that scripts/debug-unlock.sh makes for it.")
                TextButton({
                    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Code", vm.deviceCode))
                }) { Text("Copy Code") }
                // As typed, without the keyboard correcting it into words
                OutlinedTextField(unlock, { unlock = it; wrong = false }, label = { Text("Unlock") }, singleLine = true,
                    isError = wrong,
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false,
                                                      keyboardType = KeyboardType.Password),
                    supportingText = if (wrong) {{ Text("That unlock doesn't fit this phone's code") }} else null)
            }
        },
        confirmButton = { TextButton({ if (vm.unlockDebug(unlock)) onDismiss() else wrong = true }) { Text("Unlock") } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@Composable
private fun MenuItem(text: String, onDismiss: () -> Unit, onClick: () -> Unit) {
    DropdownMenuItem(text = { Text(text) }, onClick = { onDismiss(); onClick() })
}

@Composable
private fun ToggleItem(text: String, on: Boolean, onToggle: () -> Unit) {
    DropdownMenuItem(
        text = { Text(text) },
        trailingIcon = { Switch(checked = on, onCheckedChange = null, modifier = Modifier.padding(start = 8.dp)) },
        onClick = onToggle,
        modifier = Modifier.semantics { stateDescription = if (on) "On" else "Off" },
    )
}

// After each turn, when nothing on the table can be played: "Nothing to play" with Deal (or Turn Over) when a card the
// deck would turn up can be, and "No moves left" with New Game when going through the whole deck wouldn't help either.
// Or, when Hint finds FreeCell can't be won, "Can't be won from here" with Undo back to where it could, or New Game.
// Material's snackbar, placed where the iOS app puts its banner.
@Composable
private fun NoMovesBanner(vm: GameViewModel, layout: TableLayout) {
    val cantWin = vm.cantWin
    val state = vm.noMoves
    if (cantWin == null && state == null) {
        return
    }
    val turnOver = vm.game.table.deck.isEmpty()
    val (message, action) = when {
        cantWin != null -> "Can't be won from here" to if (cantWin.turnsBack != null) "Undo" else "New Game"
        state == PlayState.NeedsDeal -> "Nothing to play" to if (turnOver) "Turn Over" else "Deal"
        else -> "No moves left" to "New Game"
    }
    val act = {
        when {
            cantWin?.turnsBack != null -> vm.undoTurns(cantWin.turnsBack)
            cantWin == null && state == PlayState.NeedsDeal -> vm.deal()
            else -> vm.newGame()
        }
    }
    val density = LocalDensity.current
    Layout(
        modifier = Modifier.zIndex(20_000f).semantics { traversalIndex = 5f },
        content = {
            Snackbar(
                action = {
                    TextButton(onClick = act) { Text(action) }
                },
                modifier = Modifier.widthIn(max = 420.dp),
            ) { Text(message) }
        },
    ) { measurables, constraints ->
        val maxWidth = with(density) { layout.bannerMaxWidth.dp.roundToPx() }
        val placeable = measurables.first().measure(Constraints(maxWidth = maxWidth))
        val box = layout.banner(with(density) { placeable.width.toDp().value })
        layout(constraints.maxWidth, constraints.maxHeight) {
            val y = with(density) { (box.centerY.dp.toPx() - placeable.height / 2f).roundToInt() }
            placeable.place(with(density) { box.left.dp.roundToPx() }, y)
        }
    }
}

@Composable
private fun Dialogs(vm: GameViewModel) {
    val notice = vm.notice ?: return
    AlertDialog(
        onDismissRequest = { vm.notice = null },
        title = { Text(notice.title) },
        text = { Text(notice.message) },
        confirmButton = { TextButton({ vm.notice = null }) { Text("OK") } },
    )
}

// Reads out what just happened, such as "New game dealt", for TalkBack
@Composable
private fun Announcer(vm: GameViewModel) {
    val text = vm.announcement?.first ?: return
    Box(Modifier.size(1.dp).semantics {
        liveRegion = LiveRegionMode.Polite
        contentDescription = text
    })
}

// TalkBack can't drag cards, so each stack is one element: activate a stack to select its top card, then activate
// another stack to move it there.  Activating the deck deals.  Lower stacks also offer actions to select any card in a
// run (to move the run), and stacks with a playable top card offer an action to put it up.
@Composable
fun StackSemantics(vm: GameViewModel, layout: TableLayout) {
    val table = vm.game.table
    val selection = vm.selection
    for ((n, spot) in table.spots.withIndex()) {
        val cards = table.cards(spot)
        val hidden = table.hiddenIn(spot)
        val box = layout.stackBox(spot, cards.size, hidden)
        val selected = selection?.first == spot
        val value = when {
            cards.isEmpty() -> "Empty"
            spot.pile == Pile.Deck -> if (cards.size == 1) "1 card" else "${cards.size} cards"
            // Bottom to top, so runs can be read off
            spot.pile == Pile.Lower -> (if (hidden > 0) listOf("$hidden face down") else emptyList<String>())
                .plus(cards.drop(hidden).map { it.name }).joinToString(", ")
            else -> "${cards.last().name} on top, " + if (cards.size == 1) "1 card" else "${cards.size} cards"
        }
        val hint = when {
            spot.pile == Pile.Deck -> when {
                table.variant == Variant.Spider -> "deal a card onto every column"
                cards.isEmpty() -> "turn the deal over"
                table.variant == Variant.Klondike -> if (table.draw == 1) "deal a card" else "deal three cards"
                else -> "deal three cards"
            }
            selection != null -> if (selected) "deselect" else "move ${table.cards(selection.first)[selection.second].name} here"
            spot.pile != Pile.Upper && cards.isNotEmpty() -> "select ${cards.last().name}"
            else -> null
        }
        val actions = buildList {
            if (spot.pile == Pile.Lower) {
                for (i in cards.indices.reversed()) {
                    if (i != cards.lastIndex && table.isRun(spot, i)) {
                        add(CustomAccessibilityAction("Select ${cards[i].name}") { vm.select(spot, i); true })
                    }
                }
            }
            if (spot.pile != Pile.Upper && spot.pile != Pile.Deck && cards.isNotEmpty() &&
                table.upperSpots.any { vm.canMove(spot, cards.lastIndex, it) }) {
                add(CustomAccessibilityAction("Put up ${cards.last().name}") { vm.putUp(spot) })
            }
        }
        Box(Modifier
            .offset(box.left.dp, box.top.dp)
            .size(box.width.dp, box.height.dp)
            .zIndex(-2f)
            .semantics {
                contentDescription = table.name(spot)
                stateDescription = (if (selected) "Selected ${table.cards(spot)[selection!!.second].name}. " else "") + value
                role = Role.Button
                this.selected = selected
                traversalIndex = 2f + n / 100f
                onClick(label = hint) { vm.activate(spot); true }
                if (actions.isNotEmpty()) {
                    customActions = actions
                }
            })
    }
}
