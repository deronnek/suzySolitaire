// Finds Klondike deals that can be won, for scripts/winnable-deals.py, by the app's rules: seven columns of one to
// seven cards with the top one face up, the rest in the deck, dealt draw (1 or 3) at a time as often as it's gone
// through; columns build down in alternating colors, only a King (with any cards on it) fills an empty one, and no card
// comes back off the foundations.
//
//   klondike <draw> theory [nodes] [orders]  Whether the deal can be won at all, knowing where every card is: a
//                                            depth-first search that remembers the tables it has seen, giving up after
//                                            nodes of them.  With orders above 1, it spends half of them trying the
//                                            moves in its usual order, then the rest shared among shuffled orders.
//   klondike <draw> cunning [ways] [nodes]   Whether a careful player wins it without peeking, as solve.c plays Suze:
//                                            before each move it imagines ways the face-down cards in the columns, and
//                                            deck cards that have never come to the top of the deal, might lie,
//                                            searches each for a win, and makes the move that wins the most of them.
//                                            It never takes a move back.
//
// Reads deals (52 card ids, the shuffled order Table.deal takes for Klondike) one per line on stdin, and for each writes
//   W <ids> | <moves>     (won; moves are D for a deal or turning the deal back over, or card>U / card>L<i>)
//   L <ids>               (lost, or in theory, the search gave up)
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

static uint64_t rng = 0x2545F4914F6CDD1DULL;
static uint64_t nextRandom(void) { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return rng; }

typedef struct {
    uint8_t up[4];              // cards up per suit
    uint8_t col[7][20], n[7];   // columns, bottom first
    uint8_t hid[7];             // face-down cards at the bottom of each column
    uint8_t S[24], L, k;        // deal + deck.reversed(); the deal's top is S[k-1]
} St;

static int draw = 1;
static inline int rankOf(int c) { return c % 13 + 1; }
static inline int suitOf(int c) { return c / 13; }
static inline int isRed(int c) { int s = c / 13; return s == 1 || s == 2; }

#define UNKNOWN 52
static inline int canUp(const St *s, int c) { return c != UNKNOWN && s->up[suitOf(c)] == rankOf(c) - 1; }
static inline int colTakes(const St *s, int c, int t) {
    if (c == UNKNOWN) return 0;
    if (s->n[t] == 0) return rankOf(c) == 13;
    int top = s->col[t][s->n[t] - 1];
    return top != UNKNOWN && isRed(c) != isRed(top) && rankOf(c) == rankOf(top) - 1;
}
// Safe to put up: no card that could still need it to sit on is left down
static int safeUp(const St *s, int c) {
    if (!canUp(s, c)) return 0;
    int r = rankOf(c), red = isRed(c);
    for (int su = 0; su < 4; su++) if ((su == 1 || su == 2) != red && s->up[su] < r - 1) return 0;
    return 1;
}

// ---- tables seen in one search
#define TBITS 23
typedef struct { uint64_t hash; uint32_t gen; } Seen;
static Seen *table;
static uint32_t generation;
static uint64_t mix(uint64_t h) { h ^= h >> 33; h *= 0xff51afd7ed558ccdULL; h ^= h >> 33; h *= 0xc4ceb9fe1a85ec53ULL; h ^= h >> 33; return h; }
static uint64_t hashSt(const St *s) {
    uint64_t h = 1469598103934665603ULL;
    #define H(x) do { h ^= (uint8_t)(x); h *= 1099511628211ULL; } while (0)
    for (int i = 0; i < 4; i++) H(s->up[i]);
    H(s->L); H(draw == 1 || s->k % 3 == 0 ? 0 : s->k);
    if (draw == 1) {
        // Dealing one at a time reaches every deck card on every pass, so only which cards are left matters
        uint64_t set = 0;
        for (int i = 0; i < s->L; i++) set |= 1ULL << s->S[i];
        h = mix(h ^ set);
    }
    else for (int i = 0; i < s->L; i++) H(s->S[i]);
    // columns are interchangeable: combine them order-independently
    uint64_t lh = 0;
    for (int t = 0; t < 7; t++) {
        uint64_t x = 0x9e3779b97f4a7c15ULL + s->hid[t];
        for (int i = 0; i < s->n[t]; i++) x = mix(x ^ (s->col[t][i] + 1) * 0x100000001b3ULL);
        lh += mix(x + s->n[t]);
    }
    h = mix(h ^ lh);
    return h ? h : 1;
}
static int insert(uint64_t h) {
    uint64_t m = (1ULL << TBITS) - 1, i = h & m;
    while (table[i].gen == generation) { if (table[i].hash == h) return 0; i = (i + 1) & m; }
    table[i] = (Seen){h, generation};
    return 1;
}

// ---- moves
enum { SRC_STOCK, SRC_COL };
typedef struct { uint8_t src, from, idx, to; } Mv;  // to: 7 = up, else a column; from: stock position or column
#define UP 7
#define MAXPATH 4000

static int cardOf(const St *s, Mv m) { return m.src == SRC_STOCK ? s->S[m.from] : s->col[m.from][m.idx]; }

static void apply(St *s, Mv m) {
    if (m.src == SRC_STOCK) {
        int c = s->S[m.from];
        memmove(s->S + m.from, s->S + m.from + 1, s->L - m.from - 1);
        s->L--; s->k = m.from;
        if (m.to == UP) s->up[suitOf(c)]++; else s->col[m.to][s->n[m.to]++] = c;
    } else {
        int f = m.from, cnt = s->n[f] - m.idx;
        if (m.to == UP) s->up[suitOf(s->col[f][m.idx])]++;
        else { memcpy(s->col[m.to] + s->n[m.to], s->col[f] + m.idx, cnt); s->n[m.to] += cnt; }
        s->n[f] = m.idx;
        if (s->hid[f] > s->n[f] - (s->n[f] > 0)) s->hid[f] = s->n[f] ? s->n[f] - 1 : 0;  // the new top turns over
    }
}

// Stock positions that can come to the top of the deal, by dealing on and turning the deal back over
static int reachable(const St *s, int *out) {
    int n = 0, L = s->L;
    if (L == 0) return 0;
    if (draw == 1) { for (int p = 0; p < L; p++) out[n++] = p; return n; }
    char seen[25] = {0};
    if (s->k > 0) seen[s->k] = 1;
    for (int p = s->k; ; p += 3) { int q = p > L ? L : p; if (q > 0) seen[q] = 1; if (q == L) break; }
    for (int p = 3; ; p += 3) { int q = p > L ? L : p; seen[q] = 1; if (q == L) break; }
    for (int p = 1; p <= L; p++) if (seen[p]) out[n++] = p - 1;
    return n;
}

static int won(const St *s) { return s->up[0] + s->up[1] + s->up[2] + s->up[3] == 52; }

static void forceSafe(St *s, Mv *path, int *depth) {
    for (int found = 1; found; ) {
        found = 0;
        for (int t = 0; t < 7 && !found; t++) if (s->n[t] && safeUp(s, s->col[t][s->n[t] - 1])) {
            Mv m = {SRC_COL, t, s->n[t] - 1, UP};
            apply(s, m); path[(*depth)++] = m; found = 1;
        }
    }
}

// The moves worth trying, those most likely to help first
static int genMoves(const St *s, Mv *moves) {
    int n = 0, pos[24], np = reachable(s, pos);
    for (int t = 0; t < 7; t++) if (s->n[t] && canUp(s, s->col[t][s->n[t] - 1])) moves[n++] = (Mv){SRC_COL, t, s->n[t] - 1, UP};
    for (int i = 0; i < np; i++) if (canUp(s, s->S[pos[i]])) moves[n++] = (Mv){SRC_STOCK, pos[i], 0, UP};
    // Runs that uncover a face-down card, or empty a column, then the rest
    // the columns with the most face-down cards first
    int order[7];
    for (int t = 0; t < 7; t++) {
        int j = t;
        while (j > 0 && s->hid[order[j - 1]] < s->hid[t]) { order[j] = order[j - 1]; j--; }
        order[j] = t;
    }
    for (int pass = 0; pass < 2; pass++)
        for (int o = 0; o < 7; o++) for (int f = order[o], i = s->hid[f]; i < s->n[f]; i++) {
            int c = s->col[f][i];
            if (c == UNKNOWN) continue;
            int uncovers = i == s->hid[f];
            if (uncovers != (pass == 0)) continue;
            // A run moving off a face-up card it could equally sit on only swaps it between two matching cards, unless
            // the card under it can then go up
            if (!uncovers && !canUp(s, s->col[f][i - 1])) continue;
            // A King with nothing under it has nowhere better to be
            if (i == 0 && rankOf(c) == 13) continue;
            int empty = 0;
            for (int t = 0; t < 7; t++) {
                if (t == f || !colTakes(s, c, t)) continue;
                if (s->n[t] == 0) { if (empty) continue; empty = 1; }
                moves[n++] = (Mv){SRC_COL, f, i, t};
            }
        }
    for (int i = 0; i < np; i++) {
        int c = s->S[pos[i]], empty = 0;
        for (int t = 0; t < 7; t++) if (colTakes(s, c, t)) { if (s->n[t] == 0) { if (empty) continue; empty = 1; } moves[n++] = (Mv){SRC_STOCK, pos[i], 0, t}; }
    }
    return n;
}

// ---- searching for a win on a table where every card is known
static long nodes, limit;
static int restarts = 1, jitter;
static Mv path[MAXPATH];
static int depth;

static int dfs(St *s) {
    if (++nodes > limit || depth > MAXPATH - 60) return 0;
    int base = depth;
    forceSafe(s, path, &depth);
    if (won(s)) return 1;
    if (insert(hashSt(s))) {
        Mv moves[400];
        int n = genMoves(s, moves), mid = depth;
        if (jitter) for (int i = n - 1; i > 0; i--) { int j = nextRandom() % (i + 1); Mv t = moves[i]; moves[i] = moves[j]; moves[j] = t; }
        for (int i = 0; i < n && nodes <= limit; i++) {
            St c = *s;
            apply(&c, moves[i]);
            path[mid] = moves[i];
            depth = mid + 1;
            if (dfs(&c)) return 1;
        }
    }
    depth = base;
    return 0;
}

// Tries the moves in its usual order, then if that gives up, in a few shuffled orders, each with a share of the nodes
static int search(St *s, long nodeLimit) {
    for (jitter = 0; jitter < restarts; jitter++) {
        St c = *s;
        generation++;
        nodes = 0; depth = 0; limit = restarts == 1 ? nodeLimit : jitter == 0 ? nodeLimit / 2 : nodeLimit / 2 / (restarts - 1);
        if (dfs(&c)) return 1;
    }
    return 0;
}

// ---- playing a deal without peeking
static Mv played[MAXPATH];
static int playedCount;
static int samples = 10;
static long sampleLimit = 20000, finalLimit = 3000000;

static void play1(St *s, Mv m) { apply(s, m); played[playedCount++] = m; }
static int sameMove(Mv a, Mv b) { return a.src == b.src && a.from == b.from && a.idx == b.idx && a.to == b.to; }

static int play(St *s) {
    char seen[53] = {0};
    playedCount = 0;
    for (int turn = 0; turn < 1500 && playedCount < MAXPATH - 60; turn++) {
        forceSafe(s, played, &playedCount);
        if (won(s)) return 1;
        // What dealing through the deck shows, and the face-up cards in the columns
        int pos[24], np = reachable(s, pos);
        for (int i = 0; i < np; i++) seen[s->S[pos[i]]] = 1;
        for (int t = 0; t < 7; t++) for (int i = s->hid[t]; i < s->n[t]; i++) seen[s->col[t][i]] = 1;

        int unknown[52], nu = 0;
        for (int t = 0; t < 7; t++) for (int i = 0; i < s->hid[t]; i++) unknown[nu++] = s->col[t][i];
        for (int i = 0; i < s->L; i++) if (!seen[s->S[i]]) unknown[nu++] = s->S[i];
        if (nu == 0) {
            if (!search(s, finalLimit)) return 0;
            for (int i = 0; i < depth; i++) play1(s, path[i]);
            return won(s);
        }

        Mv cand[64]; int votes[64], nc = 0;
        for (int k = 0; k < samples; k++) {
            int deck[52];
            memcpy(deck, unknown, sizeof(int) * nu);
            for (int i = nu - 1; i > 0; i--) { int j = nextRandom() % (i + 1), t = deck[i]; deck[i] = deck[j]; deck[j] = t; }
            St guess = *s;
            int d = 0;
            for (int t = 0; t < 7; t++) for (int i = 0; i < guess.hid[t]; i++) guess.col[t][i] = deck[d++];
            for (int i = 0; i < guess.L; i++) if (!seen[guess.S[i]]) guess.S[i] = deck[d++];
            if (!search(&guess, sampleLimit) || depth == 0) continue;
            int c = 0;
            while (c < nc && !sameMove(cand[c], path[0])) c++;
            if (c == nc) { if (nc == 64) continue; cand[nc] = path[0]; votes[nc++] = 0; }
            votes[c]++;
        }
        if (nc == 0) return 0;
        int best = 0;
        for (int c = 1; c < nc; c++) if (votes[c] > votes[best]) best = c;
        play1(s, cand[best]);
    }
    return 0;
}

// Replays the moves played, writing them as the app's actions
static void writePath(const St *start) {
    St s = *start;
    for (int i = 0; i < playedCount; i++) {
        Mv m = played[i];
        if (m.src == SRC_STOCK) {
            int want = m.from + 1, guard = 0;
            while (s.k != want) {
                if (s.k == s.L) s.k = 0; else s.k = s.k + draw > s.L ? s.L : s.k + draw;
                printf(" D");
                if (++guard > 200) { fprintf(stderr, "bad deal path\n"); exit(1); }
            }
        }
        int c = cardOf(&s, m);
        if (m.to == UP) printf(" %d>U", c); else printf(" %d>L%d", c, m.to);
        apply(&s, m);
    }
}

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: klondike <draw> theory|cunning ...\n"); return 2; }
    draw = atoi(argv[1]);
    int cunning = strcmp(argv[2], "theory") != 0;
    if (cunning) {
        if (argc > 3) samples = atoi(argv[3]);
        if (argc > 4) sampleLimit = atol(argv[4]);
    }
    else {
        if (argc > 3) finalLimit = atol(argv[3]);
        if (argc > 4) restarts = atoi(argv[4]);
    }
    table = calloc(1ULL << TBITS, sizeof(Seen));
    int ids[52];
    char line[1024];
    while (fgets(line, sizeof line, stdin)) {
        char *p = line; int n = 0;
        while (n < 52) { char *e; long v = strtol(p, &e, 10); if (e == p) break; ids[n++] = (int)v; p = e; }
        if (n != 52) continue;
        St s; memset(&s, 0, sizeof s);
        int next = 0;
        for (int t = 0; t < 7; t++) { for (int i = 0; i <= t; i++) s.col[t][i] = ids[next++]; s.n[t] = t + 1; s.hid[t] = t; }
        s.L = 24;
        for (int i = 0; i < 24; i++) s.S[i] = ids[51 - i];
        rng = 0x2545F4914F6CDD1DULL;
        for (int i = 0; i < 52; i++) rng = mix(rng ^ ids[i]);
        rng |= 1;
        St start = s;
        int r;
        if (cunning) r = play(&s);
        else { r = search(&s, finalLimit); playedCount = depth; memcpy(played, path, sizeof(Mv) * depth); }
        putchar(r ? 'W' : 'L');
        for (int i = 0; i < 52; i++) printf(" %d", ids[i]);
        if (r) { printf(" |"); writePath(&start); }
        printf("\n");
        fflush(stdout);
    }
    return 0;
}
