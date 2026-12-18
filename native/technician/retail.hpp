#pragma once

// Keep each reviewed pair explicit. The update moved code, tables and globals by different amounts.
namespace technician_retail {
struct Layout {
    bool updated;
    unsigned storageManager     = updated ? 0xa2cf668 : 0xa2c85f8;
    unsigned uiManager          = updated ? 0xa2cf6b0 : 0xa2c8640;
    unsigned store              = updated ? 0x260745a : 0x2602eba;
    unsigned defaultPosition    = updated ? 0x9fac2f0 : 0x9fa52f0;
    unsigned stashSid           = updated ? 0xb0fdf58 : 0xb0f6ee8;
    unsigned initScratch        = updated ? 0x25bb782 : 0x25b71e2;
    unsigned freeScratch        = updated ? 0x2174956 : 0x21703b6;
    unsigned createStash        = updated ? 0x6baf8e0 : 0x6bab346;
    unsigned destroyContainer   = 0x0826078;
    unsigned takeAll            = 0x101f766;
    unsigned allocate           = updated ? 0x2033aca : 0x202f52a;
    unsigned leaseTable         = updated ? 0x8bdf960 : 0x8bdb420;
    unsigned bindLease          = 0x04fe052;
    unsigned destroyLease       = updated ? 0x66a9678 : 0x66a50de;
    unsigned eventBus           = updated ? 0xa2cf648 : 0xa2c85d8;
    unsigned eventDestructors   = updated ? 0x8c9a4d0 : 0x8c95f90;
    unsigned publish            = updated ? 0x22267e2 : 0x2222242;
    unsigned sidPool            = updated ? 0xb1165f8 : 0xb10f588;
    unsigned retainSid          = updated ? 0x25a0a3c : 0x259c49c;
    unsigned findSid            = updated ? 0x25eab7e : 0x25e65de;
    unsigned itemOf             = 0x0c5a3a4;
    unsigned prototype          = 0x053fcaa;
    unsigned isModule           = updated ? 0x3481292 : 0x347ccf2;
    unsigned missing            = updated ? 0x68c53ec : 0x68c0e52;
    unsigned setActive          = updated ? 0x2fc395c : 0x2fbf3bc;
    unsigned requiredSet        = updated ? 0x2fc40f6 : 0x2fbfb56;
    unsigned installUpgrade     = updated ? 0x2fc3882 : 0x2fbf2e2;
    unsigned componentOf        = 0x0650922;
    unsigned restoreCondition   = updated ? 0x68c4fd2 : 0x68c0a38;
    unsigned refresh            = updated ? 0x6c9a8b2 : 0x6c96318;
    unsigned evaluate           = updated ? 0x6c9be40 : 0x6c978a6;
    unsigned updateSlot         = updated ? 0x6d2cba4 : 0x6d2860a;
    unsigned preview            = updated ? 0x6d29090 : 0x6d24af6;
    unsigned stats              = updated ? 0x6cff142 : 0x6cfaba8;
    unsigned details            = updated ? 0x6c9cd32 : 0x6c98798;
    unsigned isWeapon           = updated ? 0x22d0892 : 0x22cc2f2;
    unsigned selectSlot         = updated ? 0x6c9ffb6 : 0x6c9ba1c;
    unsigned sound              = 0x01b13e6;
    unsigned soundId            = updated ? 0xb114ca8 : 0xb10dc38;
};

inline constexpr Layout steam26123434{false}, steam27328483{true};
inline const Layout* active = nullptr;

inline bool imageMatches(const byte* base, unsigned timestamp, unsigned size, unsigned cv, const byte (&signature)[24]) {
    if (!base || field<unsigned short>(base,0) != 0x5a4d) return false;
    const unsigned pe = field<unsigned>(base,60);
    if (pe > 4096 || field<unsigned>(base,pe) != 0x4550 || field<unsigned>(base,pe+8) != timestamp ||
        field<unsigned>(base,pe+80) != size || cv > size-24) return false;
    for (unsigned i=0; i<24; ++i) if (base[cv+i] != signature[i]) return false;
    return true;
}
inline const Layout* select(const byte* base, const byte* loader) {
    static constexpr byte original[] = {82,83,68,83,241,8,119,215,223,1,155,98,76,76,68,32,80,68,66,46,1,0,0,0};
    static constexpr byte update[] = {82,83,68,83,136,0,245,211,69,220,71,246,76,76,68,32,80,68,66,46,1,0,0,0};
    static constexpr byte loaderId[] = {82,83,68,83,141,23,173,33,57,70,14,71,151,30,241,21,180,146,72,84,22,0,0,0};
    if (!imageMatches(loader,0x6acf3f1e,0x13c0000,0x111fb60,loaderId)) return nullptr;
    if (imageMatches(base,0xb3c6c8b4,0xb95c000,0x9c21a70,update)) return &steam27328483;
    if (imageMatches(base,0x2b1aeebf,0xb954000,0x9c1a6f0,original)) return &steam26123434;
    return nullptr;
}
}
