package net.dseelig.suzesolitaire.ui

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import net.dseelig.suzesolitaire.R
import net.dseelig.suzesolitaire.game.Variant

object Rules {
    // Each game's rules, as the iOS app has them.  Text between asterisks is emphasized.
    fun rules(variant: Variant): List<String> = when (variant) {
        Variant.Suze -> suze
        Variant.Klondike -> klondike
        Variant.FreeCell -> freeCell
        Variant.Spider -> spider
    }

    private val autoMoves: List<String> = listOf(
        "Auto moves any available card to an upper stack.",
        "Auto moves *cannot* be undone, unless you have Unlimited Undo.",
    )

    val klondike: List<String> = listOf(
        "Build the four upper stacks up by suit, from Ace to King.",
        "Build the seven lower stacks down in alternating colors.",
        "Move a face-up card, with any cards on top of it, to another lower stack. A face-down card turns over once nothing covers it.",
        "Only a King, with any cards on it, may fill an empty lower stack.",
        "Tap the deck to deal one card at a time, or three with Draw Three in the Game menu. Once it's empty, tap it to turn the deal back over, as often as you like.",
    ) + autoMoves

    val freeCell: List<String> = listOf(
        "Every card is dealt face up into eight lower stacks.",
        "Build the four upper stacks up by suit, from Ace to King.",
        "Build the lower stacks down in alternating colors. Any card may fill an empty lower stack.",
        "Each of the four free cells holds one card, which can be played from there.",
        "Cards move one at a time, but you can move a run together if the empty free cells and lower stacks could carry it a card at a time: one card more than the empty free cells, doubled for each empty lower stack.",
    ) + autoMoves

    val spider: List<String> = listOf(
        "Two decks are dealt into ten lower stacks, with the top card of each face up. Choose one, two or four suits in the Game menu.",
        "Build the lower stacks down, from King to Ace, in any suit. Only a run of one suit moves together.",
        "A face-down card turns over once nothing covers it. Any card may fill an empty lower stack.",
        "Tap the deck to deal a card onto every lower stack. You can't deal while a lower stack is empty.",
        "A run of one suit from King down to Ace goes up by itself. Make all eight to win.",
    )

    private val suze: List<String> = listOf(
        "Cards must alternate colors in the lower four stacks and count down.",
        "Cards must be of the same suit in the upper four stacks and count up.",
        "Tap the deck to get three cards at a time.",
        "There are 13 face-up cards above the deck (the \"blind\").",
        "A King is \"below\" an Ace, and a Two is \"above\" an Ace.",
        "Upper stacks must start with the card dealt.",
        "Empty lower stacks may only be filled with cards from the blind.",
        "If the blind is empty, gaps may be filled with a card that is one below the card dealt to the upper stack.",
        "$5 is awarded for each card placed in an upper stack.",
        "Winning the game gains you $250.",
    ) + autoMoves

    fun styled(rule: String) = buildAnnotatedString {
        rule.split("*").forEachIndexed { i, piece ->
            if (i % 2 == 1) withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { append(piece) } else append(piece)
        }
    }
}

// The rules as a numbered list that wraps and scrolls, in the system font at the size set in Settings
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HowToPlayScreen(variant: Variant, onBack: () -> Unit) {
    val scroll = TopAppBarDefaults.pinnedScrollBehavior()
    Scaffold(
        modifier = Modifier.fillMaxSize().nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            TopAppBar(
                title = { Text(if (variant == Variant.Suze) "How to Play" else "How to Play ${variant.title}") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(painterResource(R.drawable.ic_back), contentDescription = "Back") }
                },
                scrollBehavior = scroll,
            )
        },
    ) { padding ->
        LazyColumn(contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = padding.calculateTopPadding() + 8.dp,
            bottom = padding.calculateBottomPadding() + 24.dp)) {
            itemsIndexed(Rules.rules(variant)) { i, rule ->
                val text = Rules.styled(rule)
                Row(Modifier.padding(vertical = 8.dp).clearAndSetSemantics { contentDescription = "${i + 1}. ${text.text}" }) {
                    Text("${i + 1}.", style = MaterialTheme.typography.bodyLarge, modifier = Modifier.width(36.dp))
                    Text(text, style = MaterialTheme.typography.bodyLarge)
                }
            }
        }
    }
}
