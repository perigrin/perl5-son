# ABOUTME: Which file lexicals the program's subs share is read once a translation, and whole: a sub
# ABOUTME: perl keeps in its stash as a bare code ref (no glob until it is named) is one of them.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = File::Temp->newdir;
sub put ( $name, $text ) { open my $h, '>', "$dir/$name" or die $!; print $h $text; close $h }

put( 'ScanCount.pm', <<'PERL' );
package ScanCount;
use v5.42.0;
use B::SoN ();
use SoN::FromOptree ();
no warnings 'redefine';
no strict 'refs';
my $n = 0;
my $name = SoN::FromOptree->can('_scan_file_lexicals_shared') ? '_scan_file_lexicals_shared' : '_file_lexicals_shared';
my $scan = SoN::FromOptree->can($name);
my %n;
*{"SoN::FromOptree::$name"} = sub { my $k = ++$n{ ${ SoN::FromOptree::_main_cv() } }; $n = $k if $k > $n; $scan->(@_) };
my $all = \&B::SoN::_translate_program;
*B::SoN::_translate_program = sub { my @r = $all->(@_); print STDERR "SCANS $n\n"; @r };
1;
PERL

# Two file lexicals of one name are two variables, c and c__2. The sub walked
# FIRST (a1, by name) closes over the second: the scan it asked for did not see
# z1, still a bare code ref, so a1 counted on `c` -- perl prints 2 11 3, and
# chalk printed 2 3 4.
put( 'p.pl', <<'PERL' );
use v5.36;
{ my $c = 1;  sub z1 { ++$c } }
{ my $c = 10; sub a1 { ++$c } }
print z1(), " ", a1(), " ", z1(), "\n";
PERL

my $err = qx($^X -Ilib -I$dir -MScanCount -MO=-q,SoN,sereal $dir/p.pl 2>&1 >$dir/out);
my $w = Sereal::Decoder->new->decode( do { open my $h, '<', "$dir/out"; local $/; <$h> } );
my sub vars ($g) {
    my %s = map { $_->{fields}{symbol} => 1 } grep { $_->{op} eq 'LexicalAccess' } $w->{methods}{$g}{nodes}->@*;
    return join ' ', sort keys %s;
}
is vars('main::z1'), 'c',    'the first $c';
is vars('main::a1'), 'c__2', 'the second $c, in the sub walked first';
is vars('main::__PROGRAM__'), 'c c__2', 'the program stores both';
my ($n) = $err =~ /SCANS (\d+)/;
is $n, 1, 'scanned once for each file and its subs' or diag $err;

done_testing;
