// pager.v contains the Pager interface, and the two pagers: MemoryPager keeps
// the pages in memory, and FilePager keeps them in the database file.
//
// Storage makes a new Btree for each operation on the file (see btree.v and
// Storage.open). It keeps the same FilePager, and its cache, for the next
// operation if no other connection changed the file.
//
// See https://github.com/elliotchance/vsql/issues/45.

module vsql

import encoding.binary
import os
import time

// A page that a caller gives to store_page or append_page then belongs to the
// pager, so do not change it after that. Thus read_page can return the copy of
// the pager, which is only to read. fetch_page returns a page that the caller
// can change and store again.
//
// fetch_page does not copy a page that the current statement already changed,
// if nothing read the page after that (see MemoryPager.owned). The caller
// changes the page of the pager, so it must store the page again, or the
// statement must fail.
interface Pager {
mut:
	fetch_page(page_number int) !Page
	read_page(page_number int) !Page
	// peek_page is read_page for a caller that does not keep the page, or a
	// part of it, after the next change to the B-tree. Thus fetch_page can
	// still give that page without a copy. Btree.search_page uses it.
	peek_page(page_number int) !Page
	store_page(page_number int, page Page) !
	append_page(page Page) !int
	total_pages() int
	root_page() int
	set_root_page(page_number int) !
	// free_page puts a page that is not in the B-tree now on the free list.
	// Then append_page can use the page again, and does not add a page to the
	// end. The free list is a chain of kind_free pages, which starts at
	// first_free_page.
	free_page(page_number int) !
	first_free_page() int
	// set_first_free_page starts the free list at page_number (-1 for no free
	// pages), after Btree.shrink links the free pages again.
	set_first_free_page(page_number int)
	// truncate removes the pages from total_pages to the end of the file.
	// These pages must not be in the B-tree or on the free list. vsql makes
	// the file shorter after the statement commits. See Btree.shrink.
	truncate(total_pages int)
	// replace_pages replaces all of the pages with pages (their numbers start
	// at 0), and root becomes the root page. It removes the other pages from
	// the end of the file, and there are no free pages. See Storage.vacuum.
	replace_pages(pages []Page, root int) !
	// discard forgets the pages that the current statement changed, because
	// the statement failed. See Storage.discard_statement.
	discard()
	// total_pages_read is the number of times that the pager read a page,
	// see StepWork.
	total_pages_read() u64
}

struct MemoryPager {
mut:
	// root_page is the page at the top of the B-tree, where each search starts.
	// It can change when the B-tree splits or merges pages.
	root_page int
	pages     []Page
	// dirty contains the pages that the current statement changed. The pager
	// keeps them only if the statement is successful (see commit). total is
	// the number of pages, with these changes.
	dirty map[int]Page
	// owned has the pages in dirty that fetch_page can give without a copy,
	// with the address of their data. fetch_page copied each of them from a
	// page that the statement did not change, and only the B-tree changed it
	// after that. read_page removes a page from owned, because the caller can
	// keep a part of it, such as a row.
	owned           map[int]voidptr
	total           int
	saved_root_page int
	// free is the first free page (see Pager.free_page), or -1 for none.
	free       int = -1
	saved_free int = -1
	// pages_read is the number of times that the pager read a page.
	pages_read u64
}

fn new_memory_pager() &MemoryPager {
	return &MemoryPager{}
}

// fetch_page copies the page, because the B-tree changes the data of a page in
// place before it stores it. But it does not copy a page that it copied before
// in the statement, if nothing read it after that (see owned). store_page and
// append_page do not copy the page again.
fn (mut p MemoryPager) fetch_page(page_number int) !Page {
	if data := p.owned[page_number] {
		if page := p.dirty[page_number] {
			if page.data.data == data {
				p.pages_read++
				return page
			}
		}
	}

	page := (p.read_page(page_number)!).clone()
	p.owned[page_number] = page.data.data
	return page
}

fn (mut p MemoryPager) total_pages_read() u64 {
	return p.pages_read
}

fn (mut p MemoryPager) read_page(page_number int) !Page {
	if p.owned.len > 0 {
		p.owned.delete(page_number)
	}
	return p.peek_page(page_number)
}

fn (mut p MemoryPager) peek_page(page_number int) !Page {
	p.pages_read++
	page := if page_number in p.dirty {
		unsafe { &p.dirty[page_number] }
	} else {
		unsafe { &p.pages[page_number] }
	}

	// The page is a view of the page of the pager (as with page_view of
	// FilePager). Thus, this function does not copy it. The data of the page is
	// a slice, and V never frees a slice. Thus, -autofree cannot free the page
	// of the pager through the view (https://github.com/vlang/v/issues/32937).
	return Page{
		kind: page.kind
		used: page.used
		data: unsafe { page.data[0..page.data.len] }
	}
}

// store_page keeps the page in owned only if it is the page that fetch_page
// gave. A different page can be a page that something else uses.
// The pages that MemoryPager keeps are copies (see own_copy). The reason is
// that -autofree frees the page that the caller gives. It also frees the old
// pages when store_page replaces them.
fn (mut p MemoryPager) store_page(page_number int, page Page) ! {
	// page can be a view of the page that it replaces (see read_page). Thus,
	// copy page before the old page is free.
	copy := own_page(page)
	free_dirty_page(mut p.dirty, page_number)
	p.dirty[page_number] = copy
	if data := p.owned[page_number] {
		if data != copy.data.data {
			p.owned.delete(page_number)
		}
	}
}

// free_dirty_pages frees each page that the current statement changed (see
// free_dirty_page). Then it removes all pages from dirty.
@[manualfree]
fn free_dirty_pages(mut dirty map[int]Page) {
	$if autofree {
		for page_number, _ in dirty {
			free_dirty_page(mut dirty, page_number)
		}
		// free() leaves a map that you can read but not change, so it is
		// replaced. The replaced map has nothing to free.
		unsafe { dirty.free() }
	}
	dirty = map[int]Page{}
}

fn (mut p MemoryPager) total_pages() int {
	return p.total
}

fn (mut p MemoryPager) append_page(page Page) !int {
	if p.free >= 0 {
		page_number := p.free
		p.free = next_free_page(p.read_page(page_number)!)
		p.dirty[page_number] = own_page(page)
		return page_number
	}

	p.dirty[p.total] = own_page(page)
	if p.owned.len > 0 {
		p.owned.delete(p.total)
	}
	p.total++

	return p.total - 1
}

fn (mut p MemoryPager) root_page() int {
	return p.root_page
}

fn (mut p MemoryPager) set_root_page(page_number int) ! {
	p.root_page = page_number
}

fn (mut p MemoryPager) free_page(page_number int) ! {
	// A local, because -autofree does not free a call result that is an
	// argument.
	page := new_free_page(p.free, p.read_page(page_number)!.page_size())
	p.store_page(page_number, page)!
	p.free = page_number
}

fn (mut p MemoryPager) first_free_page() int {
	return p.free
}

fn (mut p MemoryPager) set_first_free_page(page_number int) {
	p.free = page_number
}

fn (mut p MemoryPager) truncate(total_pages int) {
	for page_number, _ in p.dirty {
		if page_number >= total_pages {
			free_dirty_page(mut p.dirty, page_number)
			p.dirty.delete(page_number)
			p.owned.delete(page_number)
		}
	}
	p.total = total_pages
}

fn (mut p MemoryPager) replace_pages(pages []Page, root int) ! {
	free_dirty_pages(mut p.dirty)
	p.forget_owned()
	for i in 0 .. pages.len {
		p.dirty[i] = pages[i].clone()
	}
	p.total = pages.len
	p.root_page = root
	p.free = -1
}

// commit keeps the pages that the current statement changed. It moves the
// pages and does not copy them. It frees the pages that they replace, because
// -autofree does not free an element of an array when you replace it.
@[manualfree]
fn (mut p MemoryPager) commit() {
	// The pager stays after the statement ends. Replace only the pages that
	// changed. Do not copy all of them, because nothing changes a stored page
	// in place.
	for p.pages.len < p.total {
		p.pages << Page{}
	}
	p.pages.trim(p.total)
	for i, _ in p.dirty {
		$if autofree {
			unsafe { p.pages[i].data.free() }
		}
		// Move the page with vmemcpy, because -autofree clones a page that you
		// assign (with Page.clone). This is also true for a pointer.
		mut page := unsafe { &p.dirty[i] }
		unsafe { vmemcpy(&p.pages[i], page, int(sizeof(Page))) }
		// The page moved. Thus, when the code below frees the map, it must not
		// free the page.
		page.data.flags |= .nofree
	}

	$if autofree {
		// free() leaves a map that you can read but not change, so it is
		// replaced. The replaced map has nothing to free.
		unsafe { p.dirty.free() }
	}
	p.dirty = map[int]Page{}
	p.forget_owned()
	p.saved_root_page = p.root_page
	p.saved_free = p.free
}

fn (mut p MemoryPager) discard() {
	free_dirty_pages(mut p.dirty)
	p.forget_owned()
	p.total = p.pages.len
	p.root_page = p.saved_root_page
	p.free = p.saved_free
}

// forget_owned empties owned, because the pages are not dirty now. A new map is
// faster than clear() on a large map, see Btree.forget_written.
fn (mut p MemoryPager) forget_owned() {
	if p.owned.len > 0 {
		p.owned = map[int]voidptr{}
	}
}

struct FilePager {
	page_size int
mut:
	file        os.File
	total_pages int
	// dirty contains the pages that changed. vsql writes them to the file only
	// at the end of the statement (see wal_prepare).
	dirty map[int][]u8
	// owned has the pages in dirty that fetch_page can give without a copy,
	// with the address of their data. store_page made each of them in the
	// current statement, and only the B-tree changed it after that (see
	// MemoryPager.owned).
	owned map[int]voidptr
	// root_page is the page at the top of the B-tree, where each search starts.
	// It can change when the B-tree splits or merges pages.
	root_page int
	// cache keeps a maximum of cache_size pages that the pager read from the
	// file. Thus, if it reads them again, it does not read the file. vsql uses
	// the pager only while the file has a lock, so the file cannot change
	// during that time. The next statement uses the pager again only if no
	// other connection changed the file before it (see Storage.open).
	//
	// cache_order is the page numbers in the order that the pager added them.
	// It is a ring that starts at cache_next. When the cache is full, the
	// pager removes the oldest page.
	cache_size  int
	cache       map[int][]u8
	cache_order []int
	cache_next  int
	// retired is the data of the pages that this statement removed from the
	// cache (with -autofree). The next statement frees them (see begin). A
	// page that the pager read is a view of the data in the cache (see
	// page_view), and the statement can still use the page.
	retired []voidptr
	// undo has each page that the current statement changed, as it was before
	// the statement. If the page was not dirty, it is in undo_new instead.
	// The other undo fields are the values from before the statement. Thus
	// discard can put back the dirty pages from before the statement. There
	// are such pages only when a transaction keeps its pages until it ends
	// (see Storage.prepare_commit).
	undo             map[int][]u8
	undo_new         map[int]bool
	undo_total_pages int
	undo_root_page   int
	undo_free_page   int
	// free is the first free page (see Pager.free_page), or -1 for none.
	free int = -1
	// file_total_pages is the number of pages in the file. It is less than
	// total_pages until vsql writes the new pages.
	file_total_pages int
	// pages_read is the number of times that the pager read a page.
	pages_read u64
	// io_ns is the time that the pager waited for the file to read pages
	// that were not in memory, in nanoseconds (see Connection.io_wait_ns).
	io_ns u64
}

// new_file_pager needs a file that already has a database (see
// init_database_file). cache_size is the number of pages to keep in memory
// (see ConnectionOptions.cache_size), or 0 to keep no pages.
fn new_file_pager(mut file os.File, page_size int, root_page int, cache_size int) !&FilePager {
	file.seek(0, .end) or { return sqlstate_58030('unable seek end: ${err}') }

	file_len := file.tell() or { return sqlstate_58030('unable to get file length: ${err}') }

	return &FilePager{
		file:             file
		page_size:        page_size
		root_page:        root_page
		// The header is before page 0, and it is not a page.
		total_pages:      int((file_len - header_size) / i64(page_size))
		file_total_pages: int((file_len - header_size) / i64(page_size))
		cache_size:       cache_size
	}
}

// fetch_page gives the page in dirty, and not a copy, if it is in owned. Then
// store_page changes only the header of that page.
fn (mut p FilePager) fetch_page(page_number int) !Page {
	if owned := p.owned[page_number] {
		if data := p.dirty[page_number] {
			if data.data == owned {
				fault_point('read_page')!
				p.pages_read++
				return page_view(data)
			}
		}
	}

	return (p.read_page(page_number)!).clone()
}

fn (mut p FilePager) total_pages_read() u64 {
	return p.pages_read
}

fn (mut p FilePager) read_page(page_number int) !Page {
	if p.owned.len > 0 {
		p.owned.delete(page_number)
	}
	return p.peek_page(page_number)
}

fn (mut p FilePager) peek_page(page_number int) !Page {
	// The fault is first, so a test can make each read fail. This includes a
	// read of a page that is in memory.
	fault_point('read_page')!
	p.pages_read++

	if data := p.dirty[page_number] {
		return page_view(data)
	}

	if data := p.cache[page_number] {
		return page_view(data)
	}

	// The header is before page 0.
	start := time.sys_mono_now()
	p.file.seek(int(header_size) + (p.page_size * page_number), .start) or {
		return sqlstate_58030('unable to seek: ${err}')
	}

	mut buf := []u8{len: p.page_size}
	p.file.read(mut buf) or {
		return sqlstate_58030('unable to read from file: ${err}')
	}
	p.io_ns += io_ns_since(start)
	if !p.make_room_in_cache(page_number) {
		return page_view(buf)
	}
	// Keep buf here. Do not give it to cache_page. With -autofree,
	// cache_page keeps a copy of buf, and then vsql does not free buf.
	p.cache[page_number] = buf

	// An if guard borrows the data. Thus, read the data with an if guard.
	// With -autofree, "p.cache[page_number]" moves the data out of the map.
	if data := p.cache[page_number] {
		return page_view(data)
	}
	return error('page ${page_number} is not cached')
}

// cache_page keeps a copy of data in the cache. If the cache is full, it
// removes the oldest page.
fn (mut p FilePager) cache_page(page_number int, data []u8) {
	if p.make_room_in_cache(page_number) {
		p.cache[page_number] = data
	}
}

// make_room_in_cache makes room in the cache for page_number. If the cache is
// full, it removes the oldest page. It is false if there is no cache.
fn (mut p FilePager) make_room_in_cache(page_number int) bool {
	if p.cache_size <= 0 {
		return false
	}

	if p.cache_order.len < p.cache_size {
		p.cache_order << page_number
	} else {
		$if autofree {
			p.retire_cached(p.cache_order[p.cache_next])
		}
		p.cache.delete(p.cache_order[p.cache_next])
		p.cache_order[p.cache_next] = page_number
		p.cache_next = (p.cache_next + 1) % p.cache_size
	}
	return true
}

// The receiver is a pointer. Thus, V does not copy it to the heap (and leak
// it).

fn (page &Page) clone() Page {
	return Page{
		kind: page.kind
		used: page.used
		data: page.data.clone()
	}
}

// page_view is the page in buf (see Page.bytes). The page and buf use the same
// memory, so do not change buf while you use the page.
fn page_view(buf []u8) Page {
	return Page{
		kind: buf[0]
		used: binary.big_endian_u16_at(buf, 2)
		// Without unsafe, V copies the slice.
		data: unsafe { buf[page_header_size..] }
	}
}

fn (page Page) bytes() []u8 {
	mut b := new_bytes_with_capacity(page_header_size + page.data.len)
	b.write_u8(page.kind)
	b.write_u8(0) // flags
	b.write_u16(page.used)
	// The checksum (u32) and log sequence number (u64) are not used yet.
	b.write_zeros(12)
	b.write_u8s(page.data)

	return b.bytes()
}

// store_page copies the page, unless it is the page in owned that fetch_page
// gave. Then the data is already in place, and only the header changes.
fn (mut p FilePager) store_page(page_number int, page Page) ! {
	if owned := p.owned[page_number] {
		if mut data := p.dirty[page_number] {
			if data.data == owned && page.data.data == voidptr(unsafe { &u8(owned) + page_header_size }) {
				data[0] = page.kind
				binary.big_endian_put_u16_at(mut data, page.used, 2)
				return
			}
		}
	}

	if page_number !in p.undo && page_number !in p.undo_new {
		if data := p.dirty[page_number] {
			// -autofree frees the page in dirty when the code below replaces
			// it. Thus, undo must have a different copy.
			$if autofree {
				p.undo[page_number] = data.clone()
			} $else {
				p.undo[page_number] = data
			}
		} else {
			p.undo_new[page_number] = true
		}
	}
	data := page.bytes()
	p.dirty[page_number] = data
	// See MemoryPager.fetch_page.
	$if !autofree {
		p.owned[page_number] = data.data
	}
}

// begin starts each statement that changes the database. Call it at the
// start of the statement, so that discard knows what to put back.
fn (mut p FilePager) begin() {
	p.undo.clear()
	p.undo_new.clear()
	p.free_retired()
	// A page that an earlier statement made goes into undo when the statement
	// stores it, so the statement must not change it in place.
	p.forget_owned()
	p.undo_total_pages = p.total_pages
	p.undo_root_page = p.root_page
	p.undo_free_page = p.free
}

// discard forgets the changes of the current statement. It keeps the pages
// that earlier statements of the transaction changed (see begin).
fn (mut p FilePager) discard() {
	for page_number, _ in p.undo_new {
		p.dirty.delete(page_number)
	}
	for page_number, data in p.undo {
		p.dirty[page_number] = data
	}
	p.total_pages = p.undo_total_pages
	p.root_page = p.undo_root_page
	p.free = p.undo_free_page
	p.begin()

	// A page that a statement committed before (see wal_prepare) can be
	// different from the page in the cache, which the pager read before the
	// change. free() leaves a map that you can read but not change, so it is
	// replaced. The replaced map has nothing to free.
	$if autofree {
		unsafe { p.cache.free() }
		p.cache_order.clear()
	} $else {
		p.cache_order = []int{}
	}
	p.cache = map[int][]u8{}
	p.cache_next = 0
}

// committed puts the dirty pages in the cache, as they are now. Call it after
// vsql writes the dirty pages to the file.
fn (mut p FilePager) committed() {
	for page_number, _ in p.dirty {
		if page_number in p.cache {
			p.cache[page_number] = p.dirty[page_number]
		} else {
			p.cache_page(page_number, p.dirty[page_number])
		}
	}
	// A new map is faster than clear() on a large map, see Btree.forget_written.
	if p.dirty.len > 0 {
		p.dirty = map[int][]u8{}
	}
	p.forget_owned()
	p.file_total_pages = p.total_pages
}

// drop_dirty forgets each page that vsql did not write to the file. Thus the
// next read of the page reads the file (see Storage.drop_kept_pages). If the
// statement fails, discard puts the pages back, like each other change.
fn (mut p FilePager) drop_dirty(root_page int, free_page int) {
	for page_number, data in p.dirty {
		if page_number !in p.undo && page_number !in p.undo_new {
			p.undo[page_number] = data
		}
	}
	p.dirty = map[int][]u8{}
	p.forget_owned()
	p.total_pages = p.file_total_pages
	p.root_page = root_page
	p.free = free_page
}

// forget_owned empties owned (see MemoryPager.forget_owned).
fn (mut p FilePager) forget_owned() {
	if p.owned.len > 0 {
		p.owned = map[int]voidptr{}
	}
}

fn (mut p FilePager) total_pages() int {
	return p.total_pages
}

fn (mut p FilePager) append_page(page Page) !int {
	if p.free >= 0 {
		page_number := p.free
		p.free = next_free_page(p.read_page(page_number)!)
		p.store_page(page_number, page)!
		return page_number
	}

	p.store_page(p.total_pages, page) or { return sqlstate_58030('unable to store page: ${err}') }
	p.total_pages++

	return p.total_pages - 1
}

fn (mut p FilePager) root_page() int {
	return p.root_page
}

fn (mut p FilePager) set_root_page(page_number int) ! {
	p.root_page = page_number
}

fn (mut p FilePager) free_page(page_number int) ! {
	p.store_page(page_number, new_free_page(p.free, p.page_size))!
	p.free = page_number
}

fn (mut p FilePager) first_free_page() int {
	return p.free
}

fn (mut p FilePager) set_first_free_page(page_number int) {
	p.free = page_number
}

// truncate changes only the number of pages. vsql does not write the pages
// after that number (see wal_prepare), and wal_checkpoint makes the file that
// length. truncate also removes the pages after the end from the cache. Thus,
// if a statement adds a page there later, the pager does not use an old page
// from the cache.
fn (mut p FilePager) truncate(total_pages int) {
	for page_number, _ in p.cache {
		if page_number >= total_pages {
			p.cache.delete(page_number)
		}
	}
	p.total_pages = total_pages
}

// replace_pages changes only the pages in memory. wal_checkpoint makes the file
// shorter when it writes them.
fn (mut p FilePager) replace_pages(pages []Page, root int) ! {
	for i, page in pages {
		p.store_page(i, page)!
	}
	p.total_pages = pages.len
	p.root_page = root
	p.free = -1
}

// new_free_page is a kind_free page. On the free list, next is after it (-1 if
// there is no next page).
//
// The page is a value, not made by new_page. A copy of the page that new_page
// puts on the heap would not be freed.
fn new_free_page(next int, page_size int) Page {
	mut page := Page{
		kind: kind_free
		used: page_header_size
		data: []u8{len: page_size - page_header_size}
	}
	binary.big_endian_put_u32(mut page.data, u32(next))

	return page
}

// next_free_page is the page after a free page on the free list, or -1.
fn next_free_page(page Page) int {
	return int(i32(binary.big_endian_u32(page.data)))
}

// io_ns_since is the time since start (from time.sys_mono_now), in
// nanoseconds. vsql adds it to the time that it waited for the disk (see
// Connection.io_wait_ns).
fn io_ns_since(start u64) u64 {
	return time.sys_mono_now() - start
}
