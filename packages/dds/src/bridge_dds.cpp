// Тънка обвивка около DDS с прости типове, за да е лесна за dart:ffi.

#include <cstring>
#include <mutex>

#include "../third_party/dds/include/dll.h"

namespace {

// Паметта на DDS е обща, затова извикванията от различни isolate-и се редят.
std::mutex dds_mutex;
bool dds_ready = false;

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
  if (!dds_ready) {
    SetResources(DDS_MAX_MEMORY_MB, DDS_MAX_THREADS);
    dds_ready = true;
  }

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
