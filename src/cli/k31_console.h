/* Stream UTF-8 text from the model's XTML channels without printing control
 * tags. A token may end in the middle of a multibyte character. */
typedef struct {
    int in_tag, opening, used, pending;
    char tag[64], tail[4];
} K31Console;

static void k31_console_token(K31Console *s, Tok *tok, const K3ChatTemplate *t, int id)
{
    if (id == t->open_id || id == t->close_id) {
        s->in_tag = 1;
        s->opening = id == t->open_id;
        s->used = 0;
        return;
    }
    if (id == t->sep_id && s->in_tag) {
        s->in_tag = 0;
        s->tag[s->used] = 0;
        if (s->opening && !strcmp(s->tag, "response")) {
            printf("\n\nKimi> ");
            fflush(stdout);
        }
        return;
    }
    if (id < 0 || id >= tok->n_ids || tok->id_added[id]) return;
    char text[4096];
    memcpy(text, s->tail, s->pending);
    int n = s->pending + tok_decode(tok, &id, 1, text + s->pending, sizeof text - 4);
    s->pending = 0;
    if (s->in_tag) {
        if ((size_t)(s->used + n) < sizeof s->tag) {
            memcpy(s->tag + s->used, text, n);
            s->used += n;
        }
        return;
    }
    int start = n - 1;
    while (start >= 0 && (text[start] & 0xc0) == 0x80) --start;
    if (start >= 0) {
        unsigned char lead = (unsigned char)text[start];
        int width = lead >= 0xf0 ? 4 : lead >= 0xe0 ? 3 : lead >= 0xc0 ? 2 : 1;
        if (n - start < width) {
            s->pending = n - start;
            memcpy(s->tail, text + start, s->pending);
            n = start;
        }
    }
    for (int i = 0; i < n; ++i)
        if ((unsigned char)text[i] < 32 && text[i] != '\n' && text[i] != '\t') text[i] = ' ';
    fwrite(text, 1, n, stdout);
    fflush(stdout);
}

#ifdef _WIN32
static int k31_console_read(HANDLE input, char **out)
{
    wchar_t part[1024], *wide = NULL;
    size_t count = 0;
    for (;;) {
        DWORD got = 0;
        if (!ReadConsoleW(input, part, 1024, &got, NULL) || !got || part[0] == 26) {
            free(wide);
            return 0;
        }
        wchar_t *next = realloc(wide, (count + got + 1) * sizeof *wide);
        if (!next) { free(wide); return 0; }
        wide = next;
        memcpy(wide + count, part, got * sizeof *wide);
        count += got;
        if (wide[count-1] == '\n') break;
    }
    while (count && (wide[count-1] == '\r' || wide[count-1] == '\n')) --count;
    wide[count] = 0;
    int bytes = WideCharToMultiByte(CP_UTF8, 0, wide, -1, NULL, 0, NULL, NULL);
    char *line = bytes ? malloc(bytes) : NULL;
    if (line) WideCharToMultiByte(CP_UTF8, 0, wide, -1, line, bytes, NULL, NULL);
    free(wide);
    *out = line;
    return line != NULL;
}
#endif
