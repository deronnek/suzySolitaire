package net.dseelig.suzesolitaire.ui

import net.dseelig.suzesolitaire.game.Pile
import net.dseelig.suzesolitaire.game.Spot
import net.dseelig.suzesolitaire.game.Variant
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// A rectangle in dp
data class Box(val left: Float, val top: Float, val width: Float, val height: Float) {
    val right get() = left + width
    val bottom get() = top + height
    val centerX get() = left + width / 2
    val centerY get() = top + height / 2

    fun intersects(other: Box) = left < other.right && other.left < right && top < other.bottom && other.top < bottom
    fun contains(x: Float, y: Float) = x in left..right && y in top..bottom
}

// The space the system bars and display cutout take from each edge, in dp
data class Insets(val left: Float = 0f, val top: Float = 0f, val right: Float = 0f, val bottom: Float = 0f)

// Where everything on the table goes for a window of a given size, in dp, following the iOS app's layout:
//
// - New Game in the top left corner, Undo in the top right, and the "more" button in the bottom right, all the same size,
//   with the score along the bottom beside it.
// - Portrait: the blind over the deck and deal on the left, the four upper stacks over the four lower ones on the right,
//   lined up with the outer edges of New Game and Undo.
// - Landscape: two long rows between New Game and Undo, starting level with them: the blind, deck and deal, then the upper
//   stacks; and the lower stacks below the upper ones.  On a tablet, as on the iPad, the cards stop above the row of the
//   score and menu button, and the banner goes in that row, beside the menu button.  A phone needs more room to read its
//   lower stacks than the iPhone layout gives them, so they run down to the bottom of the screen beside the menu button,
//   and the score and the banner go in the bottom left corner, under the blind, deck and deal.
// - A roomy window (600dp or more both ways: a tablet, or a foldable unfolded) gets bigger buttons and margins, the large
//   card art, cards a little closer together, and stacks fanned a fixed 30dp; anything smaller gets the phone layout.
//
// The other games lay out a row of piles over a row of columns, as wide as the columns: Klondike's deck and deal on the
// left and its foundations on the right, FreeCell's free cells then its foundations, with a wider gap between them, and
// Spider's deck then its eight foundations.  In portrait the rows run from New Game's left edge to Undo's right, below them; in landscape, between
// them, starting level with them.  The columns stop above the score in either.
// density is the screen's pixels to a dp, which the deck's depth is rounded to.  bareTop is the cards' bare top margin, if
// they have one (see CardFaces.bareTop).
class TableLayout(val width: Float, val height: Float, val insets: Insets = Insets(), val variant: Variant = Variant.Suze,
                  val density: Float = 1f, val bareTop: Float? = null) {
    val roomy = min(width, height) >= 600f
    val landscape = width > height

    val buttonSize = if (roomy) 56f else 48f
    private val margin = if (roomy) 24f else 16f

    // Under the status bar, or the cutout, with a little more room in portrait
    private val buttonsTop = insets.top + if (landscape) (if (roomy) 12f else 8f) else (if (roomy) 20f else 12f)
    private val buttonsLeft = max(margin, insets.left)
    private val buttonsRight = width - max(margin, insets.right)
    // As far from the bottom as the top buttons are from the status bar, but clear of the navigation bar
    private val buttonsBelow = max(max(insets.bottom + 8f, buttonsTop - insets.top), margin)

    val newGame = Box(buttonsLeft, buttonsTop, buttonSize, buttonSize)
    val undo = Box(buttonsRight - buttonSize, buttonsTop, buttonSize, buttonSize)
    val menu = Box(buttonsRight - buttonSize, height - buttonsBelow - buttonSize, buttonSize, buttonSize)

    // How far down the cards may reach: in portrait, to just above the banner over the menu button and the score; in
    // landscape, the lower stacks to the bottom of the screen, and the blind, deck and deal to just above the banner
    val tableBottom: Float
    private val lowerBottom: Float

    val cardWidth: Float
    val cardHeight: Float
    private val positions: Map<Spot, Pair<Float, Float>>
    // How far each card in a lower stack sits below the one under it when there's room, and how far an upper stack's
    // top card sits below its first, so the starter peeks out
    private val baseSlice: Float

    // The score, wins and losses: along the bottom, level with the menu button, from the left margin to just before it
    // (in landscape, to just before the lower stacks)
    val score: Box

    init {
        val spots = mutableMapOf<Spot, Pair<Float, Float>>()
        val portraitBottom = menu.top - BANNER_SPACING - BANNER_HEIGHT - 8f
        if (variant != Variant.Suze) {
            val columns = columnCount(variant)
            val left = if (landscape) newGame.right + 16f else newGame.left
            val right = if (landscape) undo.left - 16f else undo.right
            val top = if (landscape) undo.top else undo.bottom + 10f
            tableBottom = if (landscape && roomy) menu.top - 8f else portraitBottom
            lowerBottom = tableBottom
            val gapFraction = if (roomy) 0.12f else 0.08f
            // FreeCell splits down the middle, between its free cells and upper stacks and the columns under them
            val splitFraction = if (variant == Variant.FreeCell) 0.3f else 0f
            var w = (right - left) / (columns + (columns - 1) * gapFraction + splitFraction)
            // Room in landscape for the top row and a column of a few cards under it
            val tallest = (lowerBottom - top) / (if (roomy) 2.6f else 2.3f)
            if (w * ASPECT > tallest) {
                w = tallest / ASPECT
            }
            val h = w * ASPECT
            val gap = w * gapFraction
            val split = w * splitFraction
            val rowLeft = left + (right - left - (columns * w + (columns - 1) * gap + split)) / 2
            val x = { column: Int -> rowLeft + column * (w + gap) + if (column >= columns / 2) split else 0f }
            val second = top + h + h * 0.15f
            when (variant) {
                Variant.Klondike -> {
                    spots[Spot.Deck] = x(0) to top
                    spots[Spot.Deal] = x(1) to top
                    for (i in 0 until 4) spots[Spot.upper(i)] = x(3 + i) to top
                }
                Variant.FreeCell -> for (i in 0 until 4) {
                    spots[Spot.cell(i)] = x(i) to top
                    spots[Spot.upper(i)] = x(4 + i) to top
                }
                else -> {
                    spots[Spot.Deck] = x(0) to top
                    for (i in 0 until 8) spots[Spot.upper(i)] = x(2 + i) to top
                }
            }
            for (i in 0 until columns) spots[Spot.lower(i)] = x(i) to second
            cardWidth = w; cardHeight = h
            baseSlice = if (roomy) ROOMY_SLICE else h / 2.5f
            score = Box(buttonsLeft + 4f, menu.top, max(0f, menu.left - 16f - buttonsLeft - 4f), buttonSize)
        }
        else if (landscape) {
            val top = undo.top
            val left = newGame.right + 16f
            val right = undo.left - 16f
            tableBottom = if (roomy) menu.top - 8f else portraitBottom
            lowerBottom = if (roomy) tableBottom else height - max(insets.bottom + 4f, 12f)
            // Two rows of cards, the upper stacks' starters peeking out, and room to fan the lower stacks
            var h = (lowerBottom - top) / (if (roomy) 2.8f else 3.4f)
            var w = h / ASPECT
            var gap = w / (if (roomy) 8f else 5f)
            val stacksGap = if (roomy) 0.4f else 0.6f
            val rowWidth = { 7 * w + 5 * gap + w * stacksGap }
            if (rowWidth() > right - left) {
                val scale = (right - left) / rowWidth()
                w *= scale; h *= scale; gap *= scale
            }
            val rowLeft = left + (right - left - rowWidth()) / 2
            // Enough of the upper stacks' first card shows to read it, and of each card in a lower stack
            val peek = if (roomy) ROOMY_SLICE else h * 0.3f
            val second = top + h + peek + h * (if (roomy) 0.1f else 0.08f)
            spots[Spot.Blind] = rowLeft to top
            spots[Spot.Deck] = rowLeft + w + gap to top
            spots[Spot.Deal] = rowLeft + 2 * (w + gap) to top
            val stacksLeft = rowLeft + 3 * w + 2 * gap + w * stacksGap
            for (i in 0 until 4) {
                spots[Spot.upper(i)] = stacksLeft + i * (w + gap) to top
                spots[Spot.lower(i)] = stacksLeft + i * (w + gap) to second
            }
            cardWidth = w; cardHeight = h
            baseSlice = peek
            // On a tablet the score leaves the rest of the row to the banner
            val scoreRight = if (roomy) min(buttonsLeft + 4f + ROOMY_SCORE_WIDTH, menu.left - 16f) else stacksLeft - 16f
            score = Box(buttonsLeft + 4f, menu.top, max(0f, scoreRight - buttonsLeft - 4f), buttonSize)
        }
        else {
            val left = newGame.left
            val right = undo.right
            val w = (right - left) / (if (roomy) 7.6f else 7f)
            val h = w * ASPECT
            val spacer = if (roomy) w * 0.2f else w / 15f
            val top = undo.bottom + 10f + h * 0.1f
            // The second row starts just below the blind with all 13 of its cards fanned out
            val second = top + h + 12 * FANNED_SLICE + h * 0.15f
            spots[Spot.Blind] = left to top
            spots[Spot.Deck] = left to second
            spots[Spot.Deal] = left + w * 1.4f to second
            for (i in 0 until 4) {
                val x = right - 4 * w - 3 * spacer + i * (w + spacer)
                spots[Spot.upper(i)] = x to top
                spots[Spot.lower(i)] = x to second
            }
            cardWidth = w; cardHeight = h
            baseSlice = if (roomy) ROOMY_SLICE else h / 2.5f
            tableBottom = portraitBottom
            lowerBottom = portraitBottom
            score = Box(buttonsLeft + 4f, menu.top, max(0f, menu.left - 16f - buttonsLeft - 4f), buttonSize)
        }
        positions = spots
    }

    // The top left of a spot: of its first card, or of its outline when it's empty
    fun origin(spot: Spot): Pair<Float, Float> = positions.getValue(spot)

    fun outline(spot: Spot): Box = origin(spot).let { (x, y) -> Box(x, y, cardWidth, cardHeight) }

    // How far apart the face-up cards of a stack of count cards, hidden of them face down at the bottom, are fanned: the
    // blind and deal a little, lower stacks enough to read each card, squeezed closer when a long stack would run past
    // the bottom of the table.  Face-down cards sit closer, at a fraction of that.  The other games stack their upper
    // stacks, deal and free cells squarely.
    fun slice(spot: Spot, count: Int, hidden: Int = 0): Float {
        val base = when (spot.pile) {
            // Close enough to show only a bare top margin, to the pixel
            Pile.Blind, Pile.Deal -> if (variant != Variant.Suze) 0f
                                     else bareTop?.let { max(1f, floor(cardHeight * it * density)) / density }?.let { min(FANNED_SLICE, it) }
                                          ?: FANNED_SLICE
            Pile.Lower -> baseSlice
            Pile.Upper -> if (variant == Variant.Suze) baseSlice else 0f
            Pile.Deck, Pile.Cell -> 0f
        }
        if (spot.pile == Pile.Upper || spot.pile == Pile.Deck || spot.pile == Pile.Cell || count < 2) {
            return base
        }
        val room = (if (spot.pile == Pile.Lower) lowerBottom else tableBottom) - origin(spot).second - cardHeight
        // Each face-down card takes HIDDEN_SLICE of a face-up one's room
        val steps = (count - 1 - hidden) + hidden * HIDDEN_SLICE
        return max(2f, min(base, room / steps))
    }

    // Where card index of a stack of count cards, hidden of them face down, goes.  A Suze upper stack shows its first card
    // peeking out above its top.
    fun cardBox(spot: Spot, index: Int, count: Int, hidden: Int = 0): Box {
        val (x, y) = origin(spot)
        if (spot.pile == Pile.Deck) {
            // The deck sits on its spot, as on a table: its bottom card on the outline, the rest stacked up and to the
            // left of it
            val shift = deckShift(index, count) - deckShift(0, count)
            return Box(x + shift, y + shift, cardWidth, cardHeight)
        }
        val offset = when (spot.pile) {
            Pile.Cell -> 0f
            Pile.Upper -> if (index > 0) slice(spot, count) else 0f
            else -> slice(spot, count, hidden).let { up -> min(index, hidden) * up * HIDDEN_SLICE + max(0, index - hidden) * up }
        }
        return Box(x, y + offset, cardWidth, cardHeight)
    }

    // How far below and right of the top card card index of count in the deck sits, as the iOS app's deck has them.  The
    // deck looks as thick as it is: a full deck fullDeckDepth deep and fewer cards less, to the screen's pixel, so it
    // gets thinner with every deal.  The cards' edges show a layer apart down from the top card, the bottom card's at the
    // foot.
    private fun deckShift(index: Int, count: Int): Float {
        if (count < 2) {
            return 0f
        }
        val full = fullDeckDepth
        val share = (min(count, FULL_DECK) - 1).toFloat() / (FULL_DECK - 1)
        val depth = max(1f, (full * share * density).roundToInt().toFloat()) / density
        val layers = max(1, ceil(depth / deckLayerStep).toInt())
        val layer = (count - 1 - index) * layers / (count - 1)
        return if (layer == layers) depth else layer * deckLayerStep
    }

    // How deep a full deck looks, down and right: six dp, or more for bigger cards, to the screen's pixel, which keeps the
    // deck clear of the stacks beside it
    private val fullDeckDepth get() = (FULL_DECK_LAYERS * max(1f, cardWidth / 100f) * density).roundToInt() / density

    // How far apart the edges of the deck's cards show: every other pixel, or more for bigger cards
    private val deckLayerStep get() = max(2, (cardWidth / 150f * density).roundToInt()) / density

    // The whole area a stack covers, for finding where a card is dropped.  The deck's bottom card is the one furthest
    // down.
    fun stackBox(spot: Spot, count: Int, hidden: Int = 0): Box {
        val first = cardBox(spot, 0, count, hidden)
        val last = cardBox(spot, max(0, count - 1), count, hidden)
        val top = min(first.top, last.top)
        val left = min(first.left, last.left)
        return Box(left, top, max(first.right, last.right) - left, max(first.bottom, last.bottom) - top)
    }

    // Where card index of count goes when Suze's deal is spread out to see every card in it: down from the deal's spot
    // to the foot of the table, each card's corner showing, in as few columns going right as it takes, closer together
    // if they don't all fit side by side, as the iOS app spreads it
    fun spreadBox(index: Int, count: Int): Box {
        val (x, y) = origin(Spot.Deal)
        val room = max(0f, tableBottom - y - cardHeight)
        val right = if (landscape) undo.left - 16f else undo.right
        val fitDown = max(1, (room / (cardHeight * 0.3f)).toInt() + 1)
        val columns = (count + fitDown - 1) / fitDown
        val step = if (columns > 1) min(cardWidth * 1.1f, (right - x - cardWidth) / (columns - 1)) else 0f
        val perColumn = (count + columns - 1) / columns
        val spacing = if (perColumn > 1) min(cardHeight * 0.34f, room / (perColumn - 1)) else 0f
        return Box(x + (index / perColumn) * step, y + (index % perColumn) * spacing, cardWidth, cardHeight)
    }

    // How wide the banner may be
    val bannerMaxWidth: Float get() = when {
        landscape && roomy -> max(0f, menu.left - BANNER_SPACING - score.right - BANNER_SPACING)
        landscape -> score.width
        else -> width - 32f
    }

    // Where the "nothing to play" banner goes: centered just above the menu button and the score in portrait; in a
    // tablet's landscape beside the menu button, level with it; or in a phone's landscape above the score, in the corner
    // the blind, deck and deal leave free
    fun banner(bannerWidth: Float): Box =
        if (landscape && roomy) {
            Box(menu.left - BANNER_SPACING - bannerWidth, menu.centerY - BANNER_HEIGHT / 2, bannerWidth, BANNER_HEIGHT)
        }
        else if (landscape) {
            Box(score.left, menu.top - BANNER_SPACING - BANNER_HEIGHT, bannerWidth, BANNER_HEIGHT)
        }
        else {
            Box((width - bannerWidth) / 2, menu.top - BANNER_SPACING - BANNER_HEIGHT, bannerWidth, BANNER_HEIGHT)
        }

    companion object {
        // Height / width of the card images
        const val ASPECT = 242.6669922f / 167.0869141f
        const val FANNED_SLICE = 5f
        const val BANNER_HEIGHT = 48f
        const val BANNER_SPACING = 8f
        // How far apart a roomy table fans its stacks, as the iPad does
        const val ROOMY_SLICE = 30f
        // How much closer face-down cards sit in a column than face-up ones
        const val HIDDEN_SLICE = 0.4f
        // How deep a full deck looks, in dp for a card up to 100dp wide, and how many cards that is
        const val FULL_DECK_LAYERS = 6
        const val FULL_DECK = 34

        // How many columns each game has
        fun columnCount(variant: Variant) = when (variant) {
            Variant.Suze -> 4
            Variant.Klondike -> 7
            Variant.FreeCell -> 8
            Variant.Spider -> 10
        }
        // Room for the score, wins and losses beside the banner in a tablet's landscape
        const val ROOMY_SCORE_WIDTH = 360f
    }
}
