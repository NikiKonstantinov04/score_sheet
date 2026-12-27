// Тънка обвивка около DDS с прости типове, за да е лесна за dart:ffi.

#include <cstring>
#include <mutex>

#include "../third_party/dds/include/dll.h"

namespace {

// Паметта на DDS е обща, затова извикванията от различни isolate-и се редят.
std::mutex dds_mutex;
bool dds_ready = false;

// Извиква се при заключен dds_mutex.
void prepare_dds() {
  if (dds_ready) return;
  SetResources(DDS_MAX_MEMORY_MB, DDS_MAX_THREADS);
  dds_ready = true;
}

}  // namespace

// deal: PBN, напр. "N:QJ6.K652.J85.T98 ...".
// dealer: 0 = N, 1 = E, 2 = S, 3 = W.
// vulnerable: 0 = никой, 1 = всички, 2 = NS, 3 = EW.
// out (72 числа):
//   [0..19]  взятки [strain * 4 + ръка], strain = S, H, D, C, NT; ръка = N, E, S, W
//   [20]     par от гледна точка на NS
//   [21]     брой par договори (до 10)
//   [22...]  по 5 числа: недостиг, надвзятки, ниво, цвят (NT, S, H, D, C),
//            страна (N, E, S, W, NS, EW)
// Връща 1 при успех, иначе код за грешка на DDS.
EXTERN_C DLLEXPORT int bridge_dds_analyse(
    const char* deal, int dealer, int vulnerable, int* out) {
  ddTableDealPBN pbn;
  if (std::strlen(deal) >= sizeof(pbn.cards)) return RETURN_PBN_FAULT;
  std::strcpy(pbn.cards, deal);

  std::lock_guard<std::mutex> lock(dds_mutex);
  prepare_dds();

  ddTableResults table;
  int code = CalcDDtablePBN(pbn, &table);
  if (code != RETURN_NO_FAULT) return code;

  parResultsMaster par;
  code = DealerParBin(&table, &par, dealer, vulnerable);
  if (code != RETURN_NO_FAULT) return code;

  for (int strain = 0; strain < DDS_STRAINS; strain++)
    for (int hand = 0; hand < DDS_HANDS; hand++)
      *out++ = table.resTable[strain][hand];
  *out++ = par.score;
  *out++ = par.number;
  for (int i = 0; i < par.number; i++) {
    const contractType& c = par.contracts[i];
    *out++ = c.underTricks;
    *out++ = c.overTricks;
    *out++ = c.level;
    *out++ = c.denom;
    *out++ = c.seats;
  }
  return RETURN_NO_FAULT;
}

// Взятките, които страната на ход ще вземе след всяка позволена карта, заедно
// с текущата взятка.
// deal: останалите карти в PBN, без тези в текущата взятка.
// trump: 0 = S, 1 = H, 2 = D, 3 = C, 4 = NT.
// first: кой е започнал текущата взятка: 0 = N, 1 = E, 2 = S, 3 = W.
// trick, played: картите в текущата взятка (0–3), по [цвят * 13 + ранг].
// out (52 числа): [цвят * 13 + ранг], цвят = S, H, D, C, ранг 0 = двойка;
//   -1 за карта, която не може да се играе.
// Връща 1 при успех, иначе код за грешка на DDS.
EXTERN_C DLLEXPORT int bridge_dds_cards(
    const char* deal, int trump, int first, const int* trick, int played,
    int* out) {
  dealPBN pbn = {};
  if (std::strlen(deal) >= sizeof(pbn.remainCards)) return RETURN_PBN_FAULT;
  if (played < 0 || played > 3) return RETURN_SUIT_OR_RANK;
  std::strcpy(pbn.remainCards, deal);
  pbn.trump = trump;
  pbn.first = first;
  for (int i = 0; i < played; i++) {
    pbn.currentTrickSuit[i] = trick[i] / 13;
    pbn.currentTrickRank[i] = trick[i] % 13 + 2;
  }

  std::lock_guard<std::mutex> lock(dds_mutex);
  prepare_dds();

  futureTricks result;
  // target -1 и solutions 3: точният брой взятки за всяка карта.
  const int code = SolveBoardPBN(pbn, -1, 3, 1, &result, 0);
  if (code != RETURN_NO_FAULT) return code;

  for (int i = 0; i < 52; i++) out[i] = -1;
  for (int i = 0; i < result.cards; i++) {
    int* suit = out + result.suit[i] * 13;
    suit[result.rank[i] - 2] = result.score[i];
    // Поредните карти са дадени само веднъж, останалите са в equals.
    for (int rank = 2; rank <= 14; rank++)
      if (result.equals[i] & (1 << rank)) suit[rank - 2] = result.score[i];
  }
  return RETURN_NO_FAULT;
}
