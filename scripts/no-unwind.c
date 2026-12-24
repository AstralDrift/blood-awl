/* Take the unwind tables out of a linked binary: scripts/build-blood.sh runs this on a release build.
 *
 *   no-unwind FILE
 *
 * awl never unwinds (a trap prints one line and exits), so the tables are dead bytes; the few that are
 * there come from the C library's objects. Blood's ld_flags take no --no-eh-frame-hdr, and objcopy
 * removes the sections but leaves the program header. So: zero .eh_frame and .eh_frame_hdr, and turn
 * the PT_GNU_EH_FRAME program header into PT_NULL. Nothing moves; the file keeps its size.
 */
#include <elf.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void die(const char *why) { fprintf(stderr, "no-unwind: %s\n", why); exit(1); }

int main(int argc, char **argv) {
    if (argc != 2) die("usage: no-unwind FILE");
    FILE *f = fopen(argv[1], "r+b");
    if (!f) die("cannot open the file");
    if (fseek(f, 0, SEEK_END)) die("cannot read the file");
    long size = ftell(f);
    unsigned char *b = malloc(size > 0 ? size : 1);
    rewind(f);
    if (!b || size < (long)sizeof(Elf64_Ehdr) || fread(b, 1, size, f) != (size_t)size) die("cannot read the file");
    Elf64_Ehdr *e = (Elf64_Ehdr *)b;
    if (memcmp(e->e_ident, ELFMAG, SELFMAG) || e->e_ident[EI_CLASS] != ELFCLASS64) die("not a 64-bit ELF file");
    if (e->e_phoff + (unsigned long)e->e_phnum * sizeof(Elf64_Phdr) > (unsigned long)size) die("bad program headers");
    if (e->e_shoff + (unsigned long)e->e_shnum * sizeof(Elf64_Shdr) > (unsigned long)size) die("bad section headers");
    Elf64_Phdr *p = (Elf64_Phdr *)(b + e->e_phoff);
    for (int i = 0; i < e->e_phnum; i++) if (p[i].p_type == PT_GNU_EH_FRAME) memset(&p[i], 0, sizeof p[i]); /* PT_NULL */
    Elf64_Shdr *s = (Elf64_Shdr *)(b + e->e_shoff);
    if (e->e_shnum && e->e_shstrndx < e->e_shnum) {
        Elf64_Shdr *n = &s[e->e_shstrndx];
        for (int i = 0; i < e->e_shnum; i++) {
            if (n->sh_offset + s[i].sh_name + 14 > (unsigned long)size) continue;
            const char *name = (const char *)b + n->sh_offset + s[i].sh_name;
            if (strcmp(name, ".eh_frame") && strcmp(name, ".eh_frame_hdr")) continue;
            if (s[i].sh_offset + s[i].sh_size > (unsigned long)size) die("a section is outside the file");
            memset(b + s[i].sh_offset, 0, s[i].sh_size);
        }
    }
    rewind(f);
    if (fwrite(b, 1, size, f) != (size_t)size || fclose(f)) die("cannot write the file");
    return 0;
}
