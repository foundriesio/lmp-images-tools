FROM golang:alpine
RUN apk add gcc git glib-dev make musl-dev
RUN git clone https://github.com/foundriesio/ostreeuploader.git /ostreeuploader && \
	cd /ostreeuploader && git checkout b18f2c3728c4cfc219f4c872ae58e444c212b254
RUN cd /ostreeuploader && make
RUN go install github.com/GoogleCloudPlatform/docker-credential-gcr@v2.0.5+incompatible

FROM golang:1.22.12-bookworm AS composectl
WORKDIR /build
RUN git clone https://github.com/foundriesio/composeapp.git && cd composeapp \
    && git checkout v96.1.0 && CGO_ENABLED=0 make

FROM docker:27-dind
WORKDIR /root/

ENV GARAGE_SIGN_ARCH="cli-0.7.2-48-gf606131.tgz"
ENV GARAGE_SIGN_ARCH_HASH="f20c9f3e08fff277a78786025105298322c54874ca66a753e7ad0b2ffb239502"
RUN wget https://storage.googleapis.com/public-shared-artifacts-fio/mirrors/ota-tuf-cli-releases/${GARAGE_SIGN_ARCH} \
	&& echo "${GARAGE_SIGN_ARCH_HASH}  ${GARAGE_SIGN_ARCH}" | sha256sum -c \
	&& tar -xzf ${GARAGE_SIGN_ARCH} --strip-components=1 -C /usr

RUN apk add --no-cache bash glib libarchive libcurl libsodium nss openjdk11-jre-headless python3 py3-pip boost-program_options boost-log boost-filesystem boost-log_setup parted sgdisk git lsblk skopeo ostree docker-compose py3-expandvars py3-canonicaljson py3-requests py3-yaml

# garage-sign bundles async-http-client 2.11, which only offers TLS 1.2 and older by default, so it fails with
# "Received fatal alert: protocol_version" against an endpoint that accepts TLS 1.3 only. Its launcher reads JAVA_OPTS
# and the client reads JVM system properties. A JDK 8 client never offers TLS 1.3, hence the JDK 11 above.
# Keep TLS 1.2 as a fallback.
ENV JAVA_OPTS="-Dorg.asynchttpclient.enabledProtocols=TLSv1.3,TLSv1.2"

RUN mkdir /awscli-env && python3 -m venv /awscli-env && \
     source /awscli-env/bin/activate && \
     pip3 install awscli==1.32.30 && \
     deactivate && \
     ln -s /awscli-env/bin/aws /usr/local/bin/aws


RUN wget -O /tmp/docker-app.tgz  https://github.com/docker/app/releases/download/v0.9.0-beta1/docker-app-linux.tar.gz \
	&& tar xf "/tmp/docker-app.tgz" -C /tmp/ \
	&& mkdir -p /usr/lib/docker/cli-plugins \
	&& mv "/tmp/docker-app-plugin-linux" /usr/lib/docker/cli-plugins/docker-app \
	&& rm /tmp/docker*
ENV DOCKER_CLI_EXPERIMENTAL=enabled

RUN apk add --no-cache py3-setuptools py3-six \
	&& wget https://github.com/intel/bmap-tools/archive/refs/tags/v3.6.tar.gz \
	&& tar -xzf v3.6.tar.gz \
	&& cd bmap-tools-3.6 && python3 setup.py install && cd - \
	&& rm -rf v3.6.tar.gz bmap-tools-3.6

COPY --from=0 /ostreeuploader/bin/fiopush /usr/bin/
COPY --from=0 /ostreeuploader/bin/fiocheck /usr/bin/
COPY --from=0 /ostreeuploader/bin/fiosync /usr/bin/
COPY --from=0 /go/bin/docker-credential-gcr /usr/bin/
COPY --from=composectl /build/composeapp/bin/composectl /usr/bin/
COPY compose-publish.sh /usr/bin/compose-publish

RUN wget https://github.com/docker/compose/releases/download/v2.20.2/docker-compose-linux-x86_64 -O /usr/lib/docker/cli-plugins/docker-compose \
	&& chmod +x /usr/lib/docker/cli-plugins/docker-compose

CMD bash
ENTRYPOINT []
