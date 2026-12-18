#include <cassert>
#include <cstring>
#include "../native/technician/disposal_lease.hpp"

using disposal_lease::Node;
struct Record { Node* head = nullptr; };

struct Native {
    static inline unsigned allocations = 0, deletions = 0;
    static inline bool exhausted = false;
    static inline const void* inaccessible = nullptr;

    static bool readPointer(const void* base, unsigned offset, Node*& out) {
        if (base == inaccessible) return false;
        std::memcpy(&out, static_cast<const char*>(base) + offset, sizeof(out));
        return true;
    }
    static Node* create() {
        if (exhausted) return nullptr;
        ++allocations;
        return new Node{};
    }
    static void unlink(Node* node) {
        if (!node->record) return;
        Node** link = &static_cast<Record*>(node->record)->head;
        while (*link != node) {
            assert(*link);
            link = &(*link)->next;
        }
        *link = node->next;
        node->record = nullptr;
    }
    static void bind(Node* node, void* target) {
        unlink(node);
        auto record = static_cast<Record*>(target);
        node->record = target;
        node->next = record->head;
        record->head = node;
    }
    static void destroy(Node* node) {
        unlink(node);
        ++deletions;
        delete node;
    }
    static void retire(Record& record) {
        while (record.head) unlink(record.head);
    }
};

int main() {
    disposal_lease::Lease<Native> lease;
    Record bin, second;
    assert(!lease.current(nullptr) && !lease.attach(nullptr));
    Native::exhausted = true;
    assert(!lease.attach(&bin) && !bin.head);
    Native::exhausted = false;

    // Normal close invalidates the reference before the engine reuses the same address and UID.
    assert(lease.attach(&bin) && lease.attach(&bin) && Native::allocations == 1);
    auto oldRef = bin.head;
    Node uiView{};
    Native::bind(&uiView, &bin);
    assert(lease.current(&bin) && !lease.current(&second));
    Native::retire(bin);
    assert(!bin.head && !oldRef->record && !uiView.record && !lease.current(&bin));
    Native::bind(&uiView, &bin); // A different stash occupies this cell.
    lease.reset();
    assert(bin.head == &uiView && Native::deletions == 1);

    // Abort or transition while the bin is live. Remove only our ref from the chain.
    assert(lease.attach(&bin));
    Node observer{};
    Native::bind(&observer, &bin);
    lease.reset();
    assert(bin.head == &observer && observer.next == &uiView);
    assert(!lease.current(&bin) && Native::deletions == 2);
    lease.reset();
    assert(Native::deletions == 2);

    // Even a readable stale target pointer after bulk restore cannot certify a new occupant.
    assert(lease.attach(&bin));
    auto replaced = bin.head;
    bin.head = replaced->next;
    assert(!lease.current(&bin));
    assert(lease.attach(&second));
    assert(lease.current(&second) && !lease.current(&bin));
    assert(Native::deletions == 2); // Could still receive a late native callback.
    replaced->record = nullptr;
    Native::destroy(replaced);

    // If teardown has made memory unreadable, reset must not enter stock unlink/free
    // with an unverified linked list. A later engine callback may still invalidate it.
    auto late = second.head;
    Native::inaccessible = &second;
    lease.reset();
    assert(second.head == late && Native::deletions == 3);
    Native::inaccessible = nullptr;
    Native::retire(second);
    Native::destroy(late);
    Native::retire(bin);
    assert(Native::allocations == Native::deletions);
}
