# GNU Make (nativni Windows port) bere u receptu bez shellovych metaznaku
# "fast path" — CreateProcess primo na prvni slovo, bez ohledu na SHELL.
# rm/mkdir jako holy nazev na Windows PATH neexistuji (a spousteni pres
# SHELL -c naráží na to, ze samotne MSYS bash.exe nema bez profilu/loginu
# nastavene PATH na sve vlastni usr/bin). Reseni: volat rm.exe/mkdir.exe
# primo absolutni cestou, stejne jako SJASMPLUS nize — zadny shell netreba.
RM    := C:/msys64/usr/bin/rm.exe
MKDIR := C:/msys64/usr/bin/mkdir.exe

SJASMPLUS := tools/sjasmplus-1.23.1.win/sjasmplus.exe
SRC       := src/ramtest.asm
OUTDIR    := build

VARIANTS := ramtest ramtest_serial ramtest_retention ramtest_serial_retention

DEFINES_ramtest                 :=
DEFINES_ramtest_serial           := --define SERIAL
DEFINES_ramtest_retention        := --define RETENTION
DEFINES_ramtest_serial_retention := --define SERIAL --define RETENTION

.PHONY: all clean $(VARIANTS)

all: $(VARIANTS)

$(VARIANTS): %: $(OUTDIR)/%.bin

$(OUTDIR)/%.bin: $(SRC) | $(OUTDIR)
	$(SJASMPLUS) $(DEFINES_$*) --lst=$(OUTDIR)/$*.lst --raw=$@ $(SRC)

$(OUTDIR):
	$(MKDIR) -p $(OUTDIR)

clean:
	$(RM) -rf $(OUTDIR)
