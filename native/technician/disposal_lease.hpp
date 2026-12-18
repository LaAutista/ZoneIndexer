#pragma once

namespace disposal_lease {
// Same intrusive, non-owning reference as the loot view at +0x6d8. The engine
// invalidates every such reference before it recycles an ItemContainer record.
struct Node {
    const void* vtable;
    void* record;
    Node* next;
};
static_assert(sizeof(Node) == 24 && __builtin_offsetof(Node, next) == 16);

template<class Native> class Lease {
    Node* node = nullptr;

    bool linked(void* record) const {
        if (!node || !record || node->record != record) return false;
        Node* cursor = nullptr;
        if (!Native::readPointer(record, 0, cursor)) return false;
        // Native unlink assumes membership in this chain. Verify it before traversing
        // a potentially reused cell after a restore or interrupted session change.
        for (unsigned i = 0; cursor && i < 1024; ++i) {
            if (cursor == node) return true;
            if (!Native::readPointer(cursor, 16, cursor)) return false;
        }
        return false;
    }
public:
    bool current(void* record) const { return linked(record); }

    void reset() {
        if (!node) return;
        if (!node->record || linked(node->record)) {
            // The stock deleting destructor first unlinks a still-bound node.
            Native::destroy(node);
        }
        // If a teardown made the chain unreadable, the allocation and its vtable
        // both belong to the game. Leave it valid for any late stock invalidation.
        node = nullptr;
    }

    bool attach(void* record) {
        if (!record) return false;
        if (current(record)) return true;
        reset();
        node = Native::create();
        if (!node) return false;
        Native::bind(node, record);
        if (current(record)) return true;
        reset();
        return false;
    }
};

#ifdef ZONE_INDEXER_DISPOSAL_GLUE
struct RetailLease {
    static bool readPointer(const void* base, unsigned offset, Node*& out) {
        return readStashField(reinterpret_cast<unsigned long long>(base) + offset, &out, sizeof(out));
    }
    static Node* create() {
        using Allocate = Node* (*)(unsigned long long);
        auto node = reinterpret_cast<Allocate>(game + technician_retail::active->allocate)(sizeof(Node));
        if (node) *node = {game + technician_retail::active->leaseTable, nullptr, nullptr};
        return node;
    }
    static void bind(Node* node, void* record) {
        using Bind = void (*)(Node*, void*);
        // Vtable +0x10: detach, set target, prepend the node to the target's ref list.
        reinterpret_cast<Bind>(game + technician_retail::active->bindLease)(node, record);
    }
    static void destroy(Node* node) {
        using Destroy = void* (*)(Node*, unsigned);
        // Vtable +0x00: unlink if needed, then free via the game allocator.
        reinterpret_cast<Destroy>(game + technician_retail::active->destroyLease)(node, 1);
    }
};
static Lease<RetailLease> binLease;
static bool attach(void* record) { return binLease.attach(record); }
static bool current(void* record) { return binLease.current(record); }
static void reset() { binLease.reset(); }
#endif
}
