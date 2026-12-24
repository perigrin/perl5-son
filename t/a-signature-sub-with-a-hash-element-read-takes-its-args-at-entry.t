# ABOUTME: A sub that takes its arguments by a signature and reads a hash element (a multideref) not of @_
# ABOUTME: still takes them at entry; a multideref of @_ itself is a late read of its arguments.
use v5.42.0;
use Test2::V0;
use lib 'lib';
use B;
use SoN::FromOptree;

sub sig_only ($code) { SoN::FromOptree::ModSets::args_read_by_signature_only( B::svref_2object($code) ) }

our %C;
ok sig_only( sub ( $m, $c = {} ) { %C = (); $C{$_} = 1 for keys %$m; scalar keys %$m } ), 'a package hash element by $_';
ok sig_only( sub ($m) { my $h = { a => 1 }; $h->{a} + $m } ), 'a lexical reference\'s element';
ok !sig_only( sub ($m) { $C{x} = 1; $_[0]{k} } ), 'an element through $_[0] reads @_';
ok !sig_only( sub ($m) { $C{x} = 1; $_[0][1] } ), 'an element through $_[0] (an array) reads @_';
ok !sig_only( sub ($m) { my $i = 0; $_[$i] } ), '$_[$i] reads @_';

# (the call that hands such a sub a hash element is no gap)
my $src = 'use v5.36; sub f ($m, $c = {}) { our %C; %C = (); $C{$_} = 1 for keys %$m; print scalar(keys %$m), "\n" }'
  . ' sub top ($data) { f($data->{m} // {}, $data->{c} // {}) } top({ m => { a => 1 }, c => {} });';
my $err = qx($^X -Ilib -MO=-q,SoN,sereal -e '$src' 2>&1 >/dev/null);
unlike $err, qr/GAP: a call's argument perl hands on as an SV/, 'a signature sub reading a hash element takes its arguments at entry';
done_testing;
