# ABOUTME: Every package container on the wire names its metaclass: the Impl
# ABOUTME: class whose FETCH and STORE a read or a store of it means.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir(CLEANUP => 1);

sub entrydefs ($src, $name) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\n$src\n";
    close $fh;
    my $json = qx{$^X -Ilib -MO=SoN,sereal,package=main $file 2>$dir/$name.err};
    die "no JSON emitted for $name" unless length $json;
    my $wire = Sereal::Decoder->new->decode($json);
    return map { grep { $_->{op} eq 'EntryDef' } ( $_->{nodes} // [] )->@* } values $wire->{methods}->%*;
}

sub metaclass_of ($src, $name, $sigil, $symbol) {
    my ($e) = grep { ( $_->{fields}{sigil} // '' ) eq $sigil && ( $_->{fields}{symbol} // '' ) eq $symbol } entrydefs( $src, $name );
    return $e ? $e->{fields}{metaclass} // '(none)' : '(no EntryDef)';
}

# B::SoN says which Impl class describes each container; the wire carries the
# bare name and a consumer maps it to its own Impl package. Which variables are
# special is a Perl fact, so it lives here, not in a consumer.
is( metaclass_of( 'sub probe { $main::g }',   'scalar', '$', 'g' ), 'Scalar', 'a package scalar is a Scalar' );
is( metaclass_of( 'sub probe { scalar @main::g }', 'array', '@', 'g' ), 'Array', 'a package array is an Array' );
is( metaclass_of( 'sub probe { scalar %main::g }', 'hash',  '%', 'g' ), 'Hash',  'a package hash is a Hash' );
is( metaclass_of( 'sub probe { $$ }', 'pid', '$', '$' ), 'PROCESS_ID', '$$ is a PROCESS_ID' );
is( metaclass_of( 'sub probe { $< }', 'uid', '$', '<' ), 'REAL_USER_ID', '$< is a REAL_USER_ID' );
is( metaclass_of( 'sub probe { $! }', 'err', '$', '!' ), 'OS_ERROR', '$! is an OS_ERROR' );
is( metaclass_of( 'sub probe { $/ }', 'irs', '$', '/' ), 'INPUT_RECORD_SEPARATOR', '$/ is an INPUT_RECORD_SEPARATOR' );
is( metaclass_of( 'sub probe { $SIG{INT} }', 'sig', '%', 'SIG' ), 'SIG', '%SIG is a SIG' );
is( metaclass_of( 'sub probe { scalar %ENV }', 'env', '%', 'ENV' ), 'ENV', '%ENV is an ENV' );
is( metaclass_of( 'sub probe { scalar %Foo::SIG }', 'foosig', '%', 'SIG' ), 'Hash', '%Foo::SIG is only a Hash' );
is( metaclass_of( 'sub probe { $INC{"x"} }', 'inc', '%', 'INC' ), 'INC', '%INC is an INC' );

done_testing;
