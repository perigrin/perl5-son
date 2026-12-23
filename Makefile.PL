# ABOUTME: Build script for the SoN distribution.
# ABOUTME: Uses ExtUtils::MakeMaker to compile FieldInfo.xs and the producer's C, son_*.c.

use v5.42.0;
use Config;
use ExtUtils::MakeMaker;

WriteMakefile(
    NAME             => 'SoN',
    VERSION_FROM     => 'lib/SoN.pm',
    ABSTRACT         => 'Sea of Nodes IR for Perl 5',
    AUTHOR           => 'Chris Prather <chris@prather.org>',
    LICENSE          => 'perl_5',
    MIN_PERL_VERSION => '5.044000',
    PREREQ_PM        => {
        'B' => '0',
    },
    TEST_REQUIRES    => {
        'Test2::V0' => '0',
    },
    XS               => { 'FieldInfo.xs' => 'FieldInfo.c' },
    OBJECT           => join( ' ', map { s/\.\w+\z/\$(OBJ_EXT)/r } 'FieldInfo.xs', sort glob 'son_*.c' ),
    depend           => { '$(OBJECT)' => 'son.h son_node.h' },
    CCFLAGS          => "$Config{ccflags} -Wall -Werror=implicit-function-declaration",
    META_MERGE       => {
        'meta-spec' => { version => 2 },
        resources   => {
            repository => {
                type => 'git',
                url  => 'https://github.com/perigrin/perl5-son.git',
                web  => 'https://github.com/perigrin/perl5-son',
            },
        },
    },
);
