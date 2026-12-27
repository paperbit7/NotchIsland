# NotchIsland

맥 노치를 다이나믹 아일랜드처럼 바꿔 Apple Music, YouTube, Spotify 를 조작하는 앱. macOS 14 이상.

![NotchIsland 데모](docs/demo.gif)

## 쓰는 법

- 재생 중: 노치 양옆에 앨범아트와 움직이는 막대가 뜬다.
- 마우스를 올리면 펼쳐진다. 재생/일시정지, 이전/다음, 10초 뒤로, 재생 위치, 음량, 출력 장치.
- 앨범아트를 누르면 재생 중인 앱이나 브라우저 탭으로 간다.
- 곡이 바뀌면 제목이 잠깐 내려온다.
- 재생 중인 것이 없을 때 노치에 마우스를 올리면 세 서비스의 바로가기가 나온다.
- 설정과 종료: 메뉴 막대의 음표 아이콘, 또는 섬을 우클릭.

## 빌드

    ./build.sh           # build/NotchIsland.app
    ./build.sh install   # ~/Applications 에 설치하고 실행

## 구조

- `Helper/`: 재생 정보를 읽고 명령을 보내는 부분. macOS 15.4 부터 비공개 프레임워크 MediaRemote 는
  Apple 프로세스에만 재생 정보를 주므로, `/usr/bin/perl` 이 `libMediaBridge.dylib` 을 불러와 대신 읽는다.
  Apple 이 이 경로를 막으면 동작하지 않게 되고, App Store 에는 올릴 수 없다.
- `Player.swift`: 재생 상태, `Source.swift`: 브라우저 탭으로 서비스 판별
- `Island.swift`: 크기와 상태 전환, `IslandView.swift`: 화면
- `NOTCH_ISLAND_PIN=compact|peek|expanded|drawer` 로 실행하면 그 상태로 고정된다(화면 점검용).

데모 영상: Big Buck Bunny, © Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)
