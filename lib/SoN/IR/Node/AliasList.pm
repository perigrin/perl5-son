# ABOUTME: The scalars a list hands on, taken where it stands: what a foreach, map or grep walks.
# ABOUTME: Its elements are those scalars themselves (aliases), not copies of their values.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# `map { $_->$m() } @$r`: perl pushes @$r's element scalars before the block
# runs, and walks them -- a shift in the block leaves the list whole, a store
# into an element is seen through the alias. An AliasList of the array, made
# before the loop, is that list; the loop counts it and reads its elements
# (by memory: a store through a cell is seen). Input: the array read, or any
# list perl hands on as aliases (perigrin, 2026-12-22): a call of sort, reverse
# or values, whose own arrays, `values` and greps of places are the scalars'.
# `sort` orders the scalars, once, here: not again as the loop reads them.
# Design: docs/memory/a-map-over-an-array-walks-its-scalars-as-pushed.md.
class SoN::IR::Node::AliasList :isa(SoN::IR::Value) {
    method operation() { 'AliasList' }
}

SoN::XS::overlay('SoN::IR::Node::AliasList');
