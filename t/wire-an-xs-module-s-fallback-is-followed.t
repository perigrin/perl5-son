# ABOUTME: while B::SoN compiles, an XS load inside the module's own eval dies (PerlOnJava's
# ABOUTME: model), so its pure-Perl fallback is what is followed; a bare XS load still loads.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir( CLEANUP => 1 );
{
    open my $o, '>', "$dir/Fallback.pm" or die $!;
    print $o <<'PM';
package Fallback;
our $pure = 0;
eval { require XSLoader; XSLoader::load('Fallback'); 1 } or $pure = 1;
sub quote { return "<$_[0]>" }
sub dump_it { return quote($_[0]) }
1;
PM
    close $o;
}

sub compile_src ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh $src; close $fh;
    my ( undef, $err ) = tempfile( UNLINK => 1 );
    my $json = qx($^X -Ilib -I$dir -MO=-q,SoN,sereal $pl 2>$err);
    return ( eval { Sereal::Decoder->new->decode($json) } // {}, do { local ( @ARGV, $/ ) = $err; <> } );
}

# The module wraps XSLoader::load in an eval and notes it when that dies, as
# Data::Dumper sets $Useperl.
my ( $w, $err ) = compile_src(
    qq{use Fallback;\nBEGIN { warn \$Fallback::pure ? "mode pp\\n" : "mode xs\\n" }\nprint Fallback::dump_it(1);\n} );
like $err, qr/^mode pp$/m, 'the XS load died while compiling: the fallback loaded';
ok $w->{methods}{'Fallback::dump_it'} && $w->{methods}{'Fallback::quote'},
    'the fallback\'s pure-Perl subs are on the wire';
ok( ( grep { $_->{name} eq 'Fallback' } @{ $w->{modules} // [] } ), 'and the module is followed' );

# mro loads its XS bare: no fallback, so it loads and a call to it says xs.
( $w, $err ) = compile_src(qq{use mro;\nmy \$x = \$ENV{X} // 'main';\nprint mro::get_linear_isa(\$x)->[0], "\\n";\n});   # (`f(\$h{k} // 1)` hands the element on: refused where an unknown call may store it)
my ($isa) = grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'mro::get_linear_isa' }
    @{ $w->{methods}{'main::__PROGRAM__'}{nodes} // [] };
ok $isa && $isa->{fields}{xs}, 'a module with no fallback still loads; its XS call says so'
    or diag $err;

done_testing;
