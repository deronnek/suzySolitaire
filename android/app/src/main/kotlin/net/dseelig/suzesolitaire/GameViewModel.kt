package net.dseelig.suzesolitaire

import android.animation.ValueAnimator
import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.RectF
import android.net.Uri
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import net.dseelig.suzesolitaire.game.Card
import net.dseelig.suzesolitaire.game.Dealing
import net.dseelig.suzesolitaire.game.Game
import net.dseelig.suzesolitaire.game.Hint
import net.dseelig.suzesolitaire.game.Move
import net.dseelig.suzesolitaire.game.Pile
import net.dseelig.suzesolitaire.game.PlayState
import net.dseelig.suzesolitaire.game.SavedGame
import net.dseelig.suzesolitaire.game.Session
import net.dseelig.suzesolitaire.game.Spot
import net.dseelig.suzesolitaire.game.Table
import net.dseelig.suzesolitaire.game.Variant
import net.dseelig.suzesolitaire.game.Visited
import net.dseelig.suzesolitaire.game.deal
import net.dseelig.suzesolitaire.game.freeCellSteps
import net.dseelig.suzesolitaire.game.hint
import net.dseelig.suzesolitaire.game.WinnableDeals
import net.dseelig.suzesolitaire.store.PlayUpgradeStore
import net.dseelig.suzesolitaire.store.PurchaseOutcome
import net.dseelig.suzesolitaire.store.UpgradeStore
import net.dseelig.suzesolitaire.ui.CardFaces
import net.dseelig.suzesolitaire.ui.FINISH_SLIDE_MS
import net.dseelig.suzesolitaire.ui.PASSAGE_STEP_MS
import net.dseelig.suzesolitaire.ui.TableLayout
import java.io.File
import kotlin.random.Random

// A message for a dialog, such as how a purchase went
data class Notice(val title: String, val message: String)

// How many turns Undo takes back to where FreeCell can still be won, or null if it can't
data class CantWin(val turnsBack: Int?)

// A card (and the cards on top of it) Hint points at, or the deck; changes each time so the same hint can wiggle again
data class HintTarget(val cards: List<Card>, val deck: Boolean, val serial: Int)

// The tables a FreeCell run passes through as it moves a card at a time (see freeCellSteps), the last the one it
// leaves, which the table shows its cards going through
data class Passage(val tables: List<Table>)

// The game, its settings and the Unlimited Undo purchase, kept across rotation and resizing.  Each kind of game (see
// Variant) is kept apart, with its own record and stats, and saved after every turn, so nothing is lost if Android stops
// the app in the background or the player switches to another kind and back.
class GameViewModel(application: Application) : AndroidViewModel(application) {

    private val prefs = application.getSharedPreferences("settings", Context.MODE_PRIVATE)
    val customBackFile = File(application.filesDir, "CardBack.png")

    val store: UpgradeStore = storeFactory(application, viewModelScope)

    // The kind of game being played, and each kind's game, once it's been played
    var variant by mutableStateOf(prefs.getString(VARIANT, null)?.let { name -> Variant.entries.firstOrNull { it.name == name } } ?: Variant.Suze)
        private set
    private val sessions = mutableMapOf<Variant, Session>()
    private var session: Session
    // How many suits Spider deals with, from its next new game
    var spiderSuits by mutableIntStateOf(prefs.getInt(SPIDER_SUITS, 1))
        private set
    // How many cards Klondike deals at a time, from its next new game
    var klondikeDraw by mutableIntStateOf(prefs.getInt(KLONDIKE_DRAW, 1))
        private set
    private var appOpen = false

    var game by mutableStateOf(Game.first())
        private set
    var canUndo by mutableStateOf(false)
        private set
    var autoMoves by mutableStateOf(false)
        private set
    var showsNoMoves by mutableStateOf(prefs.getBoolean(SHOWS_NO_MOVES, false))
        private set
    var highlightsDrops by mutableStateOf(prefs.getBoolean(HIGHLIGHTS_DROPS, false))
        private set
    // How New Game deals (see WinnableDeals)
    var dealing by mutableStateOf(prefs.getString(DEALING, null)?.let { name -> Dealing.entries.firstOrNull { it.name == name } } ?: Dealing.Random)
        private set
    private val winnableDeals = mutableMapOf<String, WinnableDeals>()

    // The list New Game deals from in variant, in Klondike dealing draw cards at a time
    private fun winnableDeals(dealing: Dealing, variant: Variant, draw: Int): WinnableDeals? {
        val list = dealing.list(variant, draw) ?: return null
        val file = when (list) {
            "theory" -> R.raw.deals_theory
            "cunning" -> R.raw.deals_cunning
            "klondike1_theory" -> R.raw.deals_klondike1_theory
            "klondike1_cunning" -> R.raw.deals_klondike1_cunning
            "klondike3_theory" -> R.raw.deals_klondike3_theory
            else -> R.raw.deals_klondike3_cunning
        }
        return winnableDeals.getOrPut(list) {
            val text = getApplication<Application>().resources.openRawResource(file).bufferedReader().use { it.readText() }
            WinnableDeals.parse(text, turnsRanks = variant == Variant.Suze)
        }
    }
    // Changes whenever the card back does, so the art is decoded again
    var cardBackVersion by mutableIntStateOf(0)
        private set
    // Reads cardBackVersion so whatever shows this updates when the back changes
    val hasCustomBack: Boolean get() = cardBackVersion >= 0 && customBackFile.exists()

    // What the "nothing to play" banner says, if it's showing
    var noMoves by mutableStateOf<PlayState?>(null)
        private set
    // When Hint finds FreeCell can't be won from here, a banner says so: with Undo back to where it still could be, if
    // Undo can take back that many turns, or else New Game.  It goes with the next turn.
    var cantWin by mutableStateOf<CantWin?>(null)
        private set
    var hint by mutableStateOf<HintTarget?>(null)
        private set
    // Whether Suze's deal is spread out to see every card in it, as a tap on it does, until the next touch (see
    // spreadDeal and closeDeal)
    var dealSpread by mutableStateOf(false)
        private set
    // The table the last hint's move leaves, and the moves Hint planned after it
    private var planned: Pair<Table, Hint.Moves>? = null
    // The tables the game has been through since it last got further, which hints don't lead back to
    private val visited = Visited()
    var notice by mutableStateOf<Notice?>(null)
    // Something for TalkBack to read out, such as "New game dealt"; the serial makes repeats count
    var announcement by mutableStateOf<Pair<String, Int>?>(null)
        private set
    // Whether the cards are going up by themselves to win (see finish), which nothing interrupts
    var finishing by mutableStateOf(false)
        private set
    // Whether Auto Moves is putting cards up, one at a time (see autoMove).  Play carries on meanwhile.
    var autoMoving by mutableStateOf(false)
        private set
    // An amount floating up off the score, such as the $45 a new game costs; the serial starts it afresh each time
    var scoreFloat by mutableStateOf<Pair<String, Int>?>(null)
        private set
    // Whether the player is dragging cards, which auto moves wait for
    var holding = false
    // The last turn's run going through the free cells and empty columns, and when it gets there, which auto moves and
    // a won game finishing wait for
    var passage by mutableStateOf<Passage?>(null)
        private set
    private var nextPassage: Passage? = null
    private var passageEndsAt = 0L
    // The card a TalkBack user has picked to move, and where it is (see TableScreen's stack actions)
    var selection by mutableStateOf<Pair<Spot, Int>?>(null)
        private set


    // When the player last touched the screen or cards were dealt, which the no-moves banner waits a few seconds after
    private var lastTouchAt = System.currentTimeMillis()
    private var noMovesJob: Job? = null
    private var autoMoveJob: Job? = null
    private var serial = 0

    init {
        session = session(variant)
        viewModelScope.launch {
            store.state.collect {
                for (each in sessions.values) {
                    each.unlimitedUndo = it.owned
                }
                publish(save = false)
            }
        }
        publish(save = false)
    }

    // The game of variant, from its save if it has one
    private fun session(variant: Variant): Session = sessions.getOrPut(variant) {
        val loaded = runCatching { savedGameFile(variant).readText() }.getOrNull()?.let(SavedGame::decode)
        val session = Session(loaded?.game ?: Game.first(variant, suits = spiderSuits, draw = klondikeDraw), autoMoves = loaded?.autoMoves ?: false)
        loaded?.game?.let { session.restore(it, loaded.history) }
        if (loaded != null && loaded.game == null) {
            // The saved game had been won (or couldn't be read), so deal a new one
            val cost = if (variant == Variant.Suze) Game.GAME_COST else 0
            val table = if (variant == Variant.Suze) Table.deal(Card.all.shuffled()) else Table.deal(variant, Random.Default, spiderSuits, klondikeDraw)
            session.restore(Game(table, loaded.score - cost, loaded.wins, loaded.losses, stats = loaded.stats))
        }
        session.unlimitedUndo = store.state.value.owned
        session
    }

    // MARK: Games

    // Switches to the kind of game picked in the menu's Game submenu, picking up where it was left
    fun pickVariant(variant: Variant) {
        if (variant == this.variant || finishing) {
            return
        }
        stopAutoMoves()
        save()
        session.pauseClock()
        val autoMoves = session.autoMoves
        this.variant = variant
        prefs.edit().putString(VARIANT, variant.name).apply()
        session = session(variant)
        session.autoMoves = autoMoves
        if (appOpen) {
            session.startClock()
        }
        selection = null
        hint = null
        lastTouchAt = System.currentTimeMillis()
        publish(save = false)
        announce(variant.title)
    }

    fun pickSpiderSuits(suits: Int) {
        spiderSuits = suits
        prefs.edit().putInt(SPIDER_SUITS, suits).apply()
    }

    fun pickKlondikeDraw(draw: Int) {
        klondikeDraw = draw
        prefs.edit().putInt(KLONDIKE_DRAW, draw).apply()
    }

    // What a win says: in Suze, with the money it pays
    private val winText: String get() = if (variant == Variant.Suze) "You won! $${Game.WIN_BONUS}" else "You won!"

    // MARK: Playing

    fun move(from: Spot, index: Int, to: Spot): Boolean {
        if (finishing) {
            return false
        }
        val before = game.table
        val moved = session.move(from, index, to)
        if (moved) {
            // A FreeCell run is seen going a card at a time, unless animations are off (Remove animations, in Accessibility)
            val steps = before.freeCellSteps(Move(from, index, to))
            if (steps.size > 1 && ValueAnimator.areAnimatorsEnabled()) {
                nextPassage = Passage(steps.runningFold(before) { table, step -> table.move(step.from, step.index, step.to) }.drop(1))
                passageEndsAt = System.currentTimeMillis() + steps.size * PASSAGE_STEP_MS
            }
            afterTurn()
        }
        return moved
    }

    // Waits for a run going through the free cells to get where it's going
    private suspend fun awaitPassage() {
        val left = passageEndsAt - System.currentTimeMillis()
        if (left > 0) {
            delay(left)
        }
    }

    fun canMove(from: Spot, index: Int, to: Spot) = !game.won && !finishing && game.table.canMove(from, index, to)

    fun putUp(from: Spot): Boolean {
        if (finishing) {
            return false
        }
        val moved = session.putUp(from)
        if (moved) {
            afterTurn()
        }
        return moved
    }

    fun deal() {
        if (!finishing && session.deal()) {
            lastTouchAt = System.currentTimeMillis()
            afterTurn()
        }
    }

    fun newGame() {
        if (finishing) {
            return
        }
        val wasWon = game.won
        stopAutoMoves()
        session.newGame(Random.Default, winnable = winnableDeals(dealing, variant, klondikeDraw), suits = spiderSuits, draw = klondikeDraw)
        lastTouchAt = System.currentTimeMillis()
        serial += 1
        if (variant == Variant.Suze) {
            scoreFloat = "-$${Game.GAME_COST}" to serial
        }
        publish()
        announce(if (wasWon) "New game dealt" else "New game dealt. Undo brings back the game you were playing.")
    }

    fun undo() {
        if (!finishing && session.canUndo) {
            stopAutoMoves()
            session.undo()
            publish()
            announce("Undone")
        }
    }

    private fun afterTurn() {
        publish()
        if (session.finishing) {
            finish()
        }
        else if (game.won) {
            announce(winText)
        }
        else {
            autoMove()
        }
    }

    // Puts up whatever cards Auto Moves can, one at a time at the pace a won game finishes, from wherever the table is
    // as each goes.  A turn while they're going, such as dealing quickly, adds to the cards they put up.
    private fun autoMove() {
        if (!session.autoMoves || autoMoveJob?.isActive == true) {
            return
        }
        autoMoveJob = viewModelScope.launch {
            autoMoving = true
            delay(FINISH_INTERVAL_MS)
            while (true) {
                // A card the player is dragging stays in their hand
                awaitPassage()
                while (holding) {
                    delay(FINISH_INTERVAL_MS)
                }
                if (!session.autoMoveStep()) {
                    break
                }
                publish()
                delay(FINISH_INTERVAL_MS)
            }
            if (session.game.won) {
                // Once the last card lands
                delay(FINISH_SLIDE_MS - FINISH_INTERVAL_MS)
            }
            autoMoving = false
            publish()
            if (game.won) {
                announce(winText)
            }
        }
    }

    private fun stopAutoMoves() {
        autoMoveJob?.cancel()
        autoMoveJob = null
        autoMoving = false
    }

    // Puts the rest of the cards up one at a time, then wins once the last one lands
    private fun finish() {
        finishing = true
        viewModelScope.launch {
            awaitPassage()
            delay(FINISH_INTERVAL_MS)
            while (session.finishStep()) {
                publish()
                delay(FINISH_INTERVAL_MS)
            }
            delay(FINISH_SLIDE_MS - FINISH_INTERVAL_MS)
            finishing = false
            publish()
            announce(winText)
        }
    }

    private fun publish(save: Boolean = true) {
        game = session.game
        passage = nextPassage
        nextPassage = null
        canUndo = session.canUndo
        autoMoves = session.autoMoves
        selection = selection?.takeIf { (spot, index) -> index < game.table.cards(spot).size }
        visited.add(game.table)
        cantWin = null
        dealSpread = false
        updateNoMoves()
        if (save) {
            save()
        }
    }

    // MARK: Help

    // Shows the next of the moves Hint found last time, while the table is as they left it, so a plan isn't dropped
    // halfway for a move that undoes it
    fun showHint() {
        val table = game.table
        val next = planned?.takeIf { it.first == table }?.second ?: table.hint(visited.seen)
        planned = null
        serial += 1
        when (next) {
            is Hint.Moves -> {
                val move = next.moves.first()
                if (next.moves.size > 1) {
                    planned = table.move(move.from, move.index, move.to) to Hint.Moves(next.moves.drop(1))
                }
                point(move, table)
            }
            Hint.Deal -> {
                hint = HintTarget(emptyList(), deck = true, serial = serial)
                announce(if (table.deck.isEmpty()) "Turn the deck over" else if (variant == Variant.Spider) "Deal a card onto every column" else "Deal more cards")
            }
            Hint.CantWin -> {
                noMovesJob?.cancel()
                noMoves = null
                cantWin = CantWin(session.turnsBackToAWin(CANT_WIN_LOOK_BACK))
                announce("Can't be won from here")
            }
            null -> updateNoMoves(forHint = true)
        }
    }

    // Takes back turns all at once, to where FreeCell can still be won
    fun undoTurns(turns: Int) {
        if (!finishing && session.canUndo) {
            stopAutoMoves()
            repeat(turns) { session.undo() }
            publish()
            announce("Undone")
        }
    }

    private fun point(move: Move, table: Table) {
        hint = HintTarget(table.cards(move.from).drop(move.index), deck = false, serial = serial)
        announce("Move the ${table.cards(move.from)[move.index].name} to ${table.name(move.to).lowercase()}")
    }

    // Any touch, even picking up a card and letting go without moving it, puts the no-moves banner off again
    fun touched() {
        lastTouchAt = System.currentTimeMillis()
    }

    // Spreads out Suze's deal, if there's more than its top card to see
    fun spreadDeal() {
        if (game.table.variant == Variant.Suze && game.table.deal.size > 1) {
            dealSpread = true
        }
    }

    // Puts the spread-out deal back; returns whether it was spread out, in which case the touch that does it does
    // nothing else
    fun closeDeal(): Boolean {
        val was = dealSpread
        dealSpread = false
        return was
    }

    // The banner waits until the screen has gone untouched, and cards undealt, for a few seconds, so it doesn't interrupt
    // a player still looking for a move.  A touch while it waits pushes it back: the wait finds the touch and waits again.
    private fun updateNoMoves(forHint: Boolean = false) {
        noMovesJob?.cancel()
        if (game.won || !(showsNoMoves || forHint)) {
            noMoves = null
            return
        }
        val state = game.table.playState(visited.seen).takeIf { it != PlayState.CanPlay }
        val wait = NO_MOVES_DELAY_MS - (System.currentTimeMillis() - lastTouchAt)
        if (state != null && !forHint && wait > 0) {
            noMoves = null
            noMovesJob = viewModelScope.launch {
                delay(wait)
                updateNoMoves()
            }
            return
        }
        if (state != noMoves && state != null) {
            announce(if (state == PlayState.NeedsDeal) "Nothing to play" else "No moves left")
        }
        noMoves = state
    }

    // MARK: Settings

    fun toggleAutoMoves() {
        session.autoMoves = !session.autoMoves
        publish()
    }

    fun toggleShowsNoMoves() {
        showsNoMoves = !showsNoMoves
        prefs.edit().putBoolean(SHOWS_NO_MOVES, showsNoMoves).apply()
        updateNoMoves()
    }

    // From the next new game
    fun pickDealing(dealing: Dealing) {
        this.dealing = dealing
        prefs.edit().putString(DEALING, dealing.name).apply()
    }

    fun toggleHighlightsDrops() {
        highlightsDrops = !highlightsDrops
        prefs.edit().putBoolean(HIGHLIGHTS_DROPS, highlightsDrops).apply()
    }

    fun resetStats() {
        session.resetStats()
        publish()
        announce("Stats reset")
    }

    // The game's clock runs only while the app is open
    fun appOpened() {
        appOpen = true
        session.startClock()
    }

    fun appClosed() {
        appOpen = false
        session.pauseClock()
        save()
    }

    // Crops a chosen photo to card proportions, as the iOS app does, and keeps it as the card back; its corners are
    // rounded as it's drawn, to match the faces showing
    fun setCardBack(uri: Uri?) {
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                if (uri == null) {
                    customBackFile.delete()
                }
                else {
                    runCatching {
                        val source = ImageDecoder.createSource(getApplication<Application>().contentResolver, uri)
                        val photo = ImageDecoder.decodeBitmap(source) { decoder, _, _ ->
                            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                        }
                        cardShaped(photo).compress(Bitmap.CompressFormat.PNG, 100, customBackFile.outputStream())
                    }.onFailure {
                        notice = Notice("Couldn't Use That Photo", "Try choosing a different one.")
                    }
                }
            }
            cardBackVersion += 1
        }
    }

    // MARK: Debug

    // This phone's code for unlocking the Debug menu (see DebugAccess)
    val deviceCode = DebugAccess.deviceCode(
        Settings.Secure.getString(application.contentResolver, Settings.Secure.ANDROID_ID) ?: "unknown")
    // Builds run from Android Studio or Gradle, which always have the Debug menu
    val isDebuggable = application.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
    var debugUnlocked by mutableStateOf(isDebuggable || DebugAccess.isValid(prefs.getString(DebugAccess.UNLOCK_KEY, null) ?: "", deviceCode))
        private set
    // The card faces picked in the menu's Cards › Artwork, or null for Default, the game's own
    var pickedCardFaces by mutableStateOf(
        prefs.getString(CARD_FACES_KEY, null)?.let { name ->
            // The Roboto sets that were, as their Abril Fatface twins
            val renamed = mapOf("SmallRoboto" to "SmallAbril", "LargeRoboto" to "LargeAbril")[name] ?: name
            CardFaces.entries.firstOrNull { it.name == renamed }
        })
        private set

    // The faces to show
    val cardFaces: CardFaces get() = pickedCardFaces ?: CardFaces.standard

    // Takes an unlock made by scripts/debug-unlock.sh for this phone's code; false if it doesn't fit
    fun unlockDebug(unlock: String): Boolean {
        if (!DebugAccess.isValid(unlock, deviceCode)) {
            return false
        }
        prefs.edit().putString(DebugAccess.UNLOCK_KEY, unlock.trim()).apply()
        debugUnlocked = true
        announce("Debug menu unlocked")
        return true
    }

    fun lockDebug() {
        prefs.edit().remove(DebugAccess.UNLOCK_KEY).apply()
        debugUnlocked = isDebuggable
    }

    fun pickCardFaces(faces: CardFaces?) {
        pickedCardFaces = faces
        prefs.edit().apply { if (faces == null) remove(CARD_FACES_KEY) else putString(CARD_FACES_KEY, faces.name) }.apply()
    }

    // Swaps the game for one a card from winning, without counting a loss; Undo brings back the game it replaced
    fun dealAlmostWon() {
        if (variant != Variant.Suze) {
            return
        }
        stopAutoMoves()
        session.replaceTable(DebugAccess.ALMOST_WON)
        lastTouchAt = System.currentTimeMillis()
        publish()
        announce("Almost won game dealt")
    }

    // Puts every card up and wins
    fun winNow() {
        if (session.winNow()) {
            afterTurn()
        }
    }

    // MARK: Unlimited Undo

    fun buyUnlimitedUndo(activity: Activity) {
        viewModelScope.launch {
            when (val outcome = store.buy(activity)) {
                PurchaseOutcome.Purchased -> notice = Notice("Unlimited Undo",
                    "Undo now takes back as many moves as you like, even auto moves and New Game.")
                PurchaseOutcome.Pending -> notice = Notice("Waiting for Payment",
                    "Unlimited Undo will turn on once Google Play confirms the payment.")
                PurchaseOutcome.Cancelled -> {}
                is PurchaseOutcome.Failed -> notice = Notice("Couldn't Buy Unlimited Undo", outcome.message)
            }
        }
    }

    fun refreshPurchases() {
        viewModelScope.launch { store.refresh() }
    }

    // MARK: TalkBack

    // Activating a stack selects its top card to move, moves the selected card there, or (the deck) deals
    fun activate(spot: Spot) {
        val table = game.table
        val current = selection
        when {
            spot.pile == Pile.Deck -> {
                selection = null
                deal()
            }
            current != null && current.first == spot -> {
                selection = null
                announce("Deselected")
            }
            current != null -> {
                val (from, index) = current
                val name = table.cards(from)[index].name
                selection = null
                if (move(from, index, spot)) {
                    announce("Moved $name to ${table.name(spot).lowercase()}" + if (game.won) ". You won!" else "")
                }
                else {
                    announce("$name can't go there")
                }
            }
            spot.pile != Pile.Upper && table.cards(spot).isNotEmpty() -> select(spot, table.cards(spot).lastIndex)
        }
    }

    fun select(spot: Spot, index: Int) {
        selection = spot to index
        announce("Selected ${game.table.cards(spot)[index].name}")
    }

    private fun announce(text: String) {
        serial += 1
        announcement = text to serial
    }

    // MARK: Saving

    // Suze's in SavedGame.json, as the iOS app keeps it, and the others' beside it
    private fun savedGameFile(variant: Variant) =
        File(getApplication<Application>().filesDir, if (variant == Variant.Suze) "SavedGame.json" else "SavedGame-${variant.name}.json")

    // Written a save at a time, in order, off the main thread, as the undo history can make it long
    private val saving = Dispatchers.IO.limitedParallelism(1)

    private fun save() {
        val game = session.current
        val autoMoves = session.autoMoves
        val history = session.savedHistory
        val savedGameFile = savedGameFile(variant)
        viewModelScope.launch(saving) {
            val text = SavedGame.encode(game, autoMoves, history)
            runCatching {
                val temp = File(savedGameFile.parentFile, savedGameFile.name + ".tmp")
                temp.writeText(text)
                temp.renameTo(savedGameFile)
            }
        }
    }

    companion object {
        const val SHOWS_NO_MOVES = "ShowsNoMoves"
        // How far back Undo looks for a table that can still be won, so the banner comes up at once
        const val CANT_WIN_LOOK_BACK = 30
        const val HIGHLIGHTS_DROPS = "HighlightsDrops"
        const val DEALING = "Dealing"
        const val VARIANT = "Game"
        const val SPIDER_SUITS = "SpiderSuits"
        const val KLONDIKE_DRAW = "KlondikeDraw"
        const val CARD_FACES_KEY = "CardFaces"
        const val NO_MOVES_DELAY_MS = 8_000L
        // How often the next card goes up as a won game finishes itself, or by Auto Moves
        const val FINISH_INTERVAL_MS = 160L

        // Tests and screenshot builds swap in a FakeUpgradeStore
        var storeFactory: (Application, kotlinx.coroutines.CoroutineScope) -> UpgradeStore = { app, scope -> PlayUpgradeStore(app, scope) }

        fun cardShaped(photo: Bitmap): Bitmap {
            val width = 500
            val height = (width * TableLayout.ASPECT).toInt()
            val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val scale = maxOf(width.toFloat() / photo.width, height.toFloat() / photo.height)
            val drawnWidth = photo.width * scale
            val drawnHeight = photo.height * scale
            val left = (width - drawnWidth) / 2
            val top = (height - drawnHeight) / 2
            canvas.drawBitmap(photo, null, RectF(left, top, left + drawnWidth, top + drawnHeight), Paint(Paint.FILTER_BITMAP_FLAG))
            return out
        }
    }
}
