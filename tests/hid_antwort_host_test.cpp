// Host-Test fuer die geraetefreie Antwortpruefung aus hid_antwort.h (Fehlausloesung von
// shutdown_return am 2026-10-21, .planning/debug/shutdown-return-fehlausloesung.md).
// Keine ESPHome-Abhaengigkeiten -- kompiliert mit g++ -std=c++17 gegen
// components/ups_hid als Include-Pfad, laeuft ohne Geraet und ohne Docker.
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

#include "hid_antwort.h"

using esphome::ups_hid::HidAntwortBefund;
using esphome::ups_hid::HidAntwortPruefung;
using esphome::ups_hid::hid_antwort_angenommen;
using esphome::ups_hid::hid_antwort_befund_marke;
namespace vorgaben = esphome::ups_hid::hid_antwort_vorgaben;

namespace {
int fehler = 0;

void pruefe(const char *name, bool bedingung) {
  if (bedingung) {
    std::printf("ok   - %s\n", name);
  } else {
    std::printf("FAIL - %s\n", name);
    fehler++;
  }
}

constexpr uint8_t FEATURE = 0x03;
constexpr uint8_t INPUT = 0x01;

HidAntwortBefund pr(HidAntwortPruefung &p, uint8_t typ, uint8_t id, const std::vector<uint8_t> &rahmen) {
  return p.pruefe(typ, id, rahmen.data(), rahmen.size());
}

// Rahmen aus dem Mitschnitt. Normal: 0x01 = [01 25 00 00] (raw 0x25, 4 Byte).
const std::vector<uint8_t> STATUS_NORMAL = {0x01, 0x25, 0x00, 0x00};
// Der fremde Rahmen vom 2026-10-21 hatte 6 Byte, Byte 1 = 0xE6, Byte 2 und 3 ungleich 0.
// Byte 0 ist nicht geloggt -- beide denkbaren Varianten werden geprueft.
const std::vector<uint8_t> FREMD_ID_01 = {0x01, 0xE6, 0xB8, 0x0B, 0x00, 0x00};
const std::vector<uint8_t> FREMD_ID_12 = {0x12, 0xE6, 0xB8, 0x0B, 0x00, 0x00};
}  // namespace

int main() {
  pruefe("UMLERNEN_NACH == 3", vorgaben::UMLERNEN_NACH == 3);
  pruefe("TYP_FEATURE == 0x03 (HID_REPORT_TYPE_FEATURE)", vorgaben::TYP_FEATURE == 0x03);

  {
    // A1: erste Antwort lernt die Laenge, die naechste gleich lange ist gueltig.
    HidAntwortPruefung p;
    pruefe("A1: noch nichts gelernt -> gelernte_laenge()==0", p.gelernte_laenge(FEATURE, 0x01) == 0);
    pruefe("A1: erste Antwort 0x01 (4 Byte) -> GELERNT", pr(p, FEATURE, 0x01, STATUS_NORMAL) == HidAntwortBefund::GELERNT);
    pruefe("A1: gelernte_laenge()==4", p.gelernte_laenge(FEATURE, 0x01) == 4);
    pruefe("A1: zweite Antwort 0x01 (4 Byte) -> GUELTIG", pr(p, FEATURE, 0x01, STATUS_NORMAL) == HidAntwortBefund::GUELTIG);
  }

  {
    // A2: Vorfall 2026-10-21. Nach der Lernphase (72x 4 Byte) wird der 6-Byte-Rahmen
    // verworfen -- mit Report-ID 0x01 an der Laenge, mit 0x12 schon an der ID. Der
    // naechste normale Rahmen ist wieder gueltig.
    HidAntwortPruefung p;
    for (int i = 0; i < 72; i++) {
      pr(p, FEATURE, 0x01, STATUS_NORMAL);
    }
    pruefe("A2: Vorfall, Byte 0 = 0x01, 6 Byte -> LAENGE_ABWEICHEND",
           pr(p, FEATURE, 0x01, FREMD_ID_01) == HidAntwortBefund::LAENGE_ABWEICHEND);
    pruefe("A2: Vorfall, Byte 0 = 0x12 -> FREMDE_ID", pr(p, FEATURE, 0x01, FREMD_ID_12) == HidAntwortBefund::FREMDE_ID);
    pruefe("A2: danach normaler Rahmen -> GUELTIG", pr(p, FEATURE, 0x01, STATUS_NORMAL) == HidAntwortBefund::GUELTIG);
    pruefe("A2: gelernte Laenge bleibt 4", p.gelernte_laenge(FEATURE, 0x01) == 4);
  }

  {
    // A3: Umlernen erst beim UMLERNEN_NACH-ten gleichen Abweichler in Folge.
    HidAntwortPruefung p;
    pr(p, FEATURE, 0x01, STATUS_NORMAL);
    auto b1 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    auto b2 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    auto b3 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    pruefe("A3: 6 Byte erstmals/zweitmals -> LAENGE_ABWEICHEND",
           b1 == HidAntwortBefund::LAENGE_ABWEICHEND && b2 == HidAntwortBefund::LAENGE_ABWEICHEND);
    pruefe("A3: 6 Byte zum dritten Mal in Folge -> UMGELERNT", b3 == HidAntwortBefund::UMGELERNT);
    pruefe("A3: gelernte Laenge jetzt 6", p.gelernte_laenge(FEATURE, 0x01) == 6);
    pruefe("A3: 6 Byte -> GUELTIG", pr(p, FEATURE, 0x01, FREMD_ID_01) == HidAntwortBefund::GUELTIG);
    pruefe("A3: 4 Byte jetzt -> LAENGE_ABWEICHEND",
           pr(p, FEATURE, 0x01, STATUS_NORMAL) == HidAntwortBefund::LAENGE_ABWEICHEND);
  }

  {
    // A4: Abweichler im Wechsel mit passenden Rahmen lernen nie um.
    HidAntwortPruefung p;
    pr(p, FEATURE, 0x01, STATUS_NORMAL);
    bool nie_angenommen = true;
    for (int i = 0; i < 10; i++) {
      if (hid_antwort_angenommen(pr(p, FEATURE, 0x01, FREMD_ID_01))) {
        nie_angenommen = false;
      }
      pr(p, FEATURE, 0x01, STATUS_NORMAL);
    }
    pruefe("A4: 6 Byte im Wechsel mit 4 Byte, zehnmal -> nie angenommen", nie_angenommen);
    pruefe("A4: gelernte Laenge bleibt 4", p.gelernte_laenge(FEATURE, 0x01) == 4);
  }

  {
    // A5: verschiedene Abweichler setzen den Kandidaten zurueck: 6, 5, 6 -> kein Umlernen.
    HidAntwortPruefung p;
    pr(p, FEATURE, 0x01, STATUS_NORMAL);
    const std::vector<uint8_t> fuenf = {0x01, 0x25, 0x00, 0x00, 0x00};
    auto b1 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    auto b2 = pr(p, FEATURE, 0x01, fuenf);
    auto b3 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    pruefe("A5: 6, 5, 6 -> alle LAENGE_ABWEICHEND, kein Umlernen",
           b1 == HidAntwortBefund::LAENGE_ABWEICHEND && b2 == HidAntwortBefund::LAENGE_ABWEICHEND &&
               b3 == HidAntwortBefund::LAENGE_ABWEICHEND && p.gelernte_laenge(FEATURE, 0x01) == 4);
  }

  {
    // A6: Rahmen mit fremder ID zaehlen nicht zum Umlernen: 6(ID ok), 6(fremd), 6(fremd),
    // 6(ID ok) -> erst der dritte mit passender ID lernt um.
    HidAntwortPruefung p;
    pr(p, FEATURE, 0x01, STATUS_NORMAL);
    pr(p, FEATURE, 0x01, FREMD_ID_01);
    pr(p, FEATURE, 0x01, FREMD_ID_12);
    pr(p, FEATURE, 0x01, FREMD_ID_12);
    auto b2 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    pruefe("A6: fremde IDs dazwischen zaehlen nicht (zweiter passender Abweichler -> LAENGE_ABWEICHEND)",
           b2 == HidAntwortBefund::LAENGE_ABWEICHEND);
    auto b3 = pr(p, FEATURE, 0x01, FREMD_ID_01);
    pruefe("A6: dritter passender Abweichler -> UMGELERNT", b3 == HidAntwortBefund::UMGELERNT);
  }

  {
    // A7: eine fremde ID wird auch vor jeder Lernphase verworfen und lernt nichts an.
    HidAntwortPruefung p;
    pruefe("A7: allererste Antwort mit fremder ID -> FREMDE_ID",
           pr(p, FEATURE, 0x01, FREMD_ID_12) == HidAntwortBefund::FREMDE_ID);
    pruefe("A7: nichts gelernt", p.gelernte_laenge(FEATURE, 0x01) == 0);
  }

  {
    // A8: Feature und Input derselben ID werden getrennt gelernt.
    HidAntwortPruefung p;
    pr(p, FEATURE, 0x01, STATUS_NORMAL);
    pruefe("A8: Input 0x01 erstmals mit 6 Byte -> GELERNT (eigene Tabelle)",
           pr(p, INPUT, 0x01, FREMD_ID_01) == HidAntwortBefund::GELERNT);
    pruefe("A8: Feature 0x01 bleibt bei 4", p.gelernte_laenge(FEATURE, 0x01) == 4);
    pruefe("A8: Feature 0x01 mit 6 Byte -> LAENGE_ABWEICHEND",
           pr(p, FEATURE, 0x01, FREMD_ID_01) == HidAntwortBefund::LAENGE_ABWEICHEND);
  }

  {
    // A9: Report-IDs werden getrennt gelernt (0x01 = 4, 0x12 = 2, 0x06 = 6).
    HidAntwortPruefung p;
    pr(p, FEATURE, 0x01, STATUS_NORMAL);
    pr(p, FEATURE, 0x12, {0x12, 0xE6});
    pr(p, FEATURE, 0x06, {0x06, 0x64, 0xB8, 0x0B, 0x00, 0x00});
    pruefe("A9: 0x12 mit 2 Byte -> GUELTIG", pr(p, FEATURE, 0x12, {0x12, 0xE6}) == HidAntwortBefund::GUELTIG);
    pruefe("A9: 0x06 mit 6 Byte -> GUELTIG",
           pr(p, FEATURE, 0x06, {0x06, 0x64, 0xB8, 0x0B, 0x00, 0x00}) == HidAntwortBefund::GUELTIG);
    pruefe("A9: 0x01 mit 4 Byte -> GUELTIG", pr(p, FEATURE, 0x01, STATUS_NORMAL) == HidAntwortBefund::GUELTIG);
  }

  {
    // A10: leere Antworten und Nullzeiger werden verworfen und lernen nichts an.
    HidAntwortPruefung p;
    uint8_t dummy = 0x01;
    pruefe("A10: Laenge 0 -> LEER", p.pruefe(FEATURE, 0x01, &dummy, 0) == HidAntwortBefund::LEER);
    pruefe("A10: Nullzeiger -> LEER", p.pruefe(FEATURE, 0x01, nullptr, 4) == HidAntwortBefund::LEER);
    pruefe("A10: nichts gelernt", p.gelernte_laenge(FEATURE, 0x01) == 0);
  }

  {
    // A11: Report-ID 0xFF am oberen Rand der Tabelle (kein Ueberlauf).
    HidAntwortPruefung p;
    pruefe("A11: ID 0xFF -> GELERNT", pr(p, FEATURE, 0xFF, {0xFF, 0x01}) == HidAntwortBefund::GELERNT);
    pruefe("A11: ID 0xFF gleich lang -> GUELTIG", pr(p, FEATURE, 0xFF, {0xFF, 0x02}) == HidAntwortBefund::GUELTIG);
  }

  {
    // A12: angenommen() und Marken.
    pruefe("A12: GUELTIG/GELERNT/UMGELERNT angenommen",
           hid_antwort_angenommen(HidAntwortBefund::GUELTIG) && hid_antwort_angenommen(HidAntwortBefund::GELERNT) &&
               hid_antwort_angenommen(HidAntwortBefund::UMGELERNT));
    pruefe("A12: LEER/FREMDE_ID/LAENGE_ABWEICHEND verworfen",
           !hid_antwort_angenommen(HidAntwortBefund::LEER) && !hid_antwort_angenommen(HidAntwortBefund::FREMDE_ID) &&
               !hid_antwort_angenommen(HidAntwortBefund::LAENGE_ABWEICHEND));
    pruefe("A12: Marke FREMDE_ID", std::strcmp(hid_antwort_befund_marke(HidAntwortBefund::FREMDE_ID), "fremde Report-ID") == 0);
  }

  std::printf("\n");
  if (fehler) {
    std::printf("%d Verstoss/Verstoesse gefunden.\n", fehler);
    return 1;
  }
  std::printf("Alle Pruefungen bestanden.\n");
  return 0;
}
