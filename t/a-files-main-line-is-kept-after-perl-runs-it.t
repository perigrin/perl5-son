# ABOUTME: perl frees a file's optree once `require` has run it; SoN::FileMain keeps a reference first.
# ABOUTME: Each file kept is its CV, walkable by B, with the pad it ran in and the BEGIN that loaded it.
use v5.42.0;
use Test2::V0;
use B ();
use File::Temp ();
use SoN;

my $dir = File::Temp->newdir;
sub file ($name, $src) { open my $h, '>', "$dir/$name" or die $!; print $h $src; close $h }
file('KpInner.pm', "package KpInner; my \$re = qr/b/; sub hit { \$_[0] =~ \$re } 1;\n");
file('KpOuter.pm', "package KpOuter; use KpInner; my \$f = sub { \$_[0] + 1 }; sub add { \$f->(\$_[0]) } 1;\n");
file('KpEarly.pm', "package KpEarly; my \$x = 5; sub x { \$x } if (\$x) { return 7 } \$x = 6; 1;\n");
file('KpDies.pm',  "package KpDies; my \$x = 5; die qq{no\\n};\n");
unshift @INC, "$dir";

SoN::FileMain::keep();
eval 'use KpOuter; use KpEarly; 1' or die $@;
my $died = !eval { require KpDies; 1 };
my $three = eval q(my $y = 2; $y + 1);
my @kept = SoN::FileMain::kept();   # (before Test2 loads files of its own)
ok $died, 'a file that dies still dies';
is $three, 3, 'a string eval runs as it did';

my %at = map { $_->[0] =~ s{.*/}{}r => $_ } @kept;
is [ map { $_->[0] =~ s{.*/}{}r } @kept ], [qw(KpInner.pm KpOuter.pm KpEarly.pm)],
    'each file loaded, in the order it finished; no string eval, none that died';
is [ KpInner::hit('abc'), KpOuter::add(4), KpEarly::x() ], [ 1, 5, 5 ], 'the files run as they did';

sub ops ($o) { my @n = $o->name; if ( $o->flags & B::OPf_KIDS ) { for ( my $k = $o->first; $$k; $k = $k->sibling ) { push @n, ops($k) } } @n }
sub cv_of ($file) { B::svref_2object( $at{$file}[1] ) }
my $has = sub ($file, $op) { scalar grep { $_ eq $op } ops( cv_of($file)->ROOT ) };
ok $has->( 'KpInner.pm', 'qr' ),       'its ops are there after perl let them go: the qr';
ok $has->( 'KpOuter.pm', 'anoncode' ), '... and the anon sub';
ok $has->( 'KpEarly.pm', 'return' ),   'a file left by a return is kept whole';
ok ${ cv_of('KpInner.pm')->START }, 'its first op is known';

# THE PAD AS THE FILE LEFT IT names its lexicals, and holds the very variables its subs captured.
my @names = map { ref eq 'B::PADNAME' ? $_->PV // '' : '' } cv_of('KpInner.pm')->PADLIST->ARRAYelt(0)->ARRAY;
my ($slot) = grep { $names[$_] eq '$re' } 0 .. $#names;
ok $slot, 'its pad names $re';
my $sub = B::svref_2object( \&KpInner::hit );
my @in  = map { ref eq 'B::PADNAME' ? $_->PV // '' : '' } $sub->PADLIST->ARRAYelt(0)->ARRAY;
my ($inner) = grep { $in[$_] eq '$re' } 0 .. $#in;
is ${ $sub->PADLIST->ARRAYelt(1)->ARRAYelt($inner) }, 0 + $at{'KpInner.pm'}[2][$slot], 'the $re its sub captured is the one the file made';

# WHAT LOADED IT: the BEGIN block of its `use`, so its code goes where that stands.
my $begin = B::svref_2object( $at{'KpInner.pm'}[3] );
is $begin->FILE =~ s{.*/}{}r, 'KpOuter.pm', 'KpInner was loaded by a BEGIN of KpOuter';

done_testing;
