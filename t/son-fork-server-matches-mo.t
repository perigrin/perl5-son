# ABOUTME: tools/son-fork-server.pl loads B::SoN once and forks per file; each wire it
# ABOUTME: writes must be byte-identical to `perl -MO=-q,SoN,...` of the same file.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use FindBin;
use IPC::Open2 qw(open2);

my $root   = "$FindBin::Bin/..";
my $probes = "$root/docs/research/son-ir-audit-2026-11-19/probes";
-e "$root/blib/arch/auto/SoN/SoN.so" or skip_all 'the XS is not built (perl Makefile.PL && make)';
my @inc = ( "-I$root/blib/arch", "-I$root/lib" );
my $opts = 'sereal,not_package=SoN,partial';
local $ENV{PERL_HASH_SEED}    = 0;
local $ENV{PERL_PERTURB_KEYS} = 0;

my $dir = tempdir( CLEANUP => 1 );
sub write_file ( $name, $src ) {
    open my $o, '>', "$dir/$name" or die $!;
    print $o $src;
    close $o;
    return "$dir/$name";
}

my @files = (
    map( {"$probes/$_.pl"} qw(
        t/tm22 y/yj68 t/tm11 f/o11 p/ef31 t/trl021 a/aue1
    ) ),
    write_file( 'subs.pl', "sub add (\$x, \$y) { \$x + \$y }\nmy \$n = 2;\nsub up { \$n++ }\nprint add(1, up()), qq{\\n};\n" ),
    write_file( 'line.pl', qq{my \$x = 1;\n#line 40 "elsewhere.pl"\nsub f { \$x }\nprint f(), "\\n";\n} ),
    write_file( 'fails.pl', 'sub o { $_[0] } o(7) = o(8) if 0; print "x\n";' ),
    write_file( 'useslib.pl', "use lib '$dir/co/lib';\nuse User;\nprint User::go(), qq{\\n};\n" ),
    write_file( 'phases.pl', "BEGIN { print 'b' } print 'r'; END { print 'e' }\n" ),
    write_file( 'utf8end.pl', "use utf8;\nmy \$s = join '', <DATA>;\nprint length \$s;\n__END__\n\xc3\xa9t\xc3\xa9\n" ),
    write_file( 'pkgdata.pl', "package Foo;\nprint <DATA>;\n__DATA__\nfoo\n" ),
    write_file( 'endmidline.pl', "print 1; __END__\nrest\n" ),
    write_file( 'podtail.pl', "print 1;\n=pod\n\nno cut\n" ),
    write_file( 'beginexit.pl', "BEGIN { exit 0 }\nprint 1;\n" ),
    write_file( 'empty.pl', "" ),
    write_file( 'onlysubs.pl', "sub f { 1 }\nsub g { f() + 1 }\n" ),
    write_file( 'lastif.pl', "my \$x = shift;\nif (\$x) { print 1 } else { print 2 }" ),
    write_file( 'unitcheck.pl', "UNITCHECK { print 1 }\nmy \$y = 2;\nprint \$y;\n" ),
    write_file( 'lastloop.pl', "sub f { 1 }\nfor my \$i (1, 2) { print f() }\n" ),
    write_file( 'shebangw.pl', "#!/usr/bin/perl -w\nmy \$x;\nprint \$x + 1, qq{\\n};\n" ),
);

# A chalk-style job: compiled in its checkout with -Ilib, by a relative name.
mkdir "$dir/co";
mkdir "$dir/co/lib";
write_file( 'co/lib/Helper.pm', "package Helper;\nsub twice (\$x) { 2 * \$x }\n1;\n" );
write_file( 'co/lib/User.pm', "package User;\nuse v5.42.0;\nuse Helper;\nsub go { Helper::twice(3) }\n1;\n" );

sub mo ( $file, $cwd = undef ) {
    my $cd = defined $cwd ? "cd '$cwd' && " : '';
    my $lib = defined $cwd ? '-Ilib' : '';
    return scalar qx($cd$^X @inc $lib -MO=-q,SoN,$opts '$file' 2>/dev/null);
}

my $pid = open2( my $from, my $to, $^X, "$root/tools/son-fork-server.pl", "--jobs", 2, @inc, $opts );
my %want;
for my $i ( 0 .. $#files ) {
    my $out = "$dir/$i.json";
    $want{$out} = $files[$i];
    say $to "$files[$i]\t$out";
}
say $to "lib/User.pm\t$dir/chalk.json\t$dir/co\tlib";
$want{"$dir/chalk.json"} = [ 'lib/User.pm', "$dir/co" ];
close $to;
my %done;
while ( my $line = <$from> ) {
    chomp $line;
    my ( $out, $status ) = split /\t/, $line;
    $done{$out} = $status;
}
waitpid $pid, 0;
is $?, 0, 'the server exits cleanly at the end of its input';
is [ sort keys %done ], [ sort keys %want ], 'one line back per file asked for';

for my $out ( sort keys %want ) {
    my ( $file, $cwd ) = ref $want{$out} ? $want{$out}->@* : $want{$out};
    my $got  = -e $out ? do { local ( @ARGV, $/ ) = $out; <> } : '';
    my $exp  = mo( $file, $cwd );
    if ( $file =~ /yj68/ ) { is $exp, '', "-MO writes no wire for $file: it is refused" }
    else                   { ok length $exp, "-MO wrote a wire for $file" unless $file =~ /beginexit/ }
    ok $got eq $exp, "byte-identical to -MO: $file" or diag "server wrote " . length($got) . " bytes, -MO " . length($exp);
}

done_testing;
